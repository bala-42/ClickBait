import AppKit
import ClickBaitCore
import UniformTypeIdentifiers

/// Anything dragged onto the notch from any app goes on the shelf (user's ask, 2026-11-01):
/// files from Finder or VS Code, Mail attachments, Photos, an image from a web page or Google
/// Images, the screenshot thumbnail, text. Many apps don't drag a file at all: they promise
/// one, or hand over image data or a web link. Each becomes a real file in ClickBait's shelf
/// folder. A link with nothing else is kept as a link, or a file downloaded with Internet Mode on (🌐).
/// What happened is said in the companion's pill.
@MainActor
enum ShelfDrop {
    /// Set by the app delegate: a line in the companion's pill.
    static var say: ((String, CompanionTone) -> Void)?
    /// An archive just landed on the shelf: the app offers "peek at it?".
    static var offerPeek: ((URL) -> Void)?
    /// An action on these files (peek, extract, shrink, convert, zip): a hover pill's, the drop ring's.
    static var runAction: ((ActionRequest, [URL]) -> Void)?
    /// One of the drop ring's actions, with its choice, on files picked on the Shelf.
    static var act: ((DropRing.Option, Int?, [URL]) -> Void)?
    /// Set by the notch: whether Internet Mode is on.
    static var internetOn: () -> Bool = { false }

    /// Files made from drags live here; emptied at each launch (the shelf itself is per session).
    static let folder: URL = {
        let folder = place
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }()

    /// Tests have their own: emptying this would take what's on the user's shelf.
    nonisolated static let place = NSClassFromString("XCTestCase") == nil
        ? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appending(path: "ClickBait/Shelf", directoryHint: .isDirectory)
        : FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-shelf", directoryHint: .isDirectory)

    struct Refusal: Error { let message: String }

    // MARK: Paste (user's ask, 2026-11-01)

    /// What's on the clipboard, as the same items a drag would carry: copied files (Finder's
    /// ⌘C), else a copied image, else a web link, else text.
    static func clipboardItems() -> [NSItemProvider] {
        let board = NSPasteboard.general
        if let files = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !files.isEmpty {
            return files.compactMap { NSItemProvider(contentsOf: $0) }
        }
        if let image = (board.readObjects(forClasses: [NSImage.self]) as? [NSImage])?.first {
            return [NSItemProvider(object: image)]
        }
        if let link = (board.readObjects(forClasses: [NSURL.self]) as? [URL])?.first, link.scheme?.hasPrefix("http") == true {
            return [NSItemProvider(object: link as NSURL)]
        }
        if let text = board.string(forType: .string), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return [NSItemProvider(object: text as NSString)]
        }
        return []
    }

    static var canPaste: Bool {
        let board = NSPasteboard.general
        return board.canReadObject(forClasses: [NSURL.self, NSImage.self], options: nil) || board.string(forType: .string) != nil
    }

    /// Pastes the clipboard onto the shelf, like dropping it there.
    @discardableResult
    static func paste(into shelf: ShelfStore) -> Bool {
        let items = clipboardItems()
        guard !items.isEmpty else { say?("nothing to paste", .error); return false }
        return take(items, into: shelf)
    }

    private static var pasteMonitor: Any?
    /// The shelf is on screen (set by its view): ⌘V goes to it only then.
    static var shelfShown = false

    /// ⌘V while the notch is the key window and the shelf shows: pastes onto it. Typing in
    /// a text field there (the quick note, a rename) keeps its own paste.
    static func listenForPaste(shelf: ShelfStore) {
        guard pasteMonitor == nil else { return }
        pasteMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
                  event.charactersIgnoringModifiers?.lowercased() == "v",
                  let window = event.window, window.level == WindowLayers.notch,
                  !(window.firstResponder is NSText) else { return event }
            guard MainActor.assumeIsolated({ shelfShown }) else { return event }
            MainActor.assumeIsolated { _ = paste(into: shelf) }
            return nil
        }
    }

    /// Makes the notch the key window, so ⌘V reaches it (it doesn't take focus by itself).
    static func focusNotch() {
        NSApp.windows.first { $0.isVisible && $0.canBecomeKey && $0.level == WindowLayers.notch }?.makeKey()
    }

    /// Files onto the clipboard, a picture as itself too, with a word by the companion.
    static func copy(_ files: [URL]) {
        let board = NSPasteboard.general
        board.clearContents()
        var objects: [NSPasteboardWriting] = files.map { $0 as NSURL }
        if files.count == 1, let image = NSImage(contentsOf: files[0]) { objects.insert(image, at: 0) }
        board.writeObjects(objects)
        say?(files.count == 1 ? "copied \(files[0].lastPathComponent) ✓" : "copied \(files.count) files ✓", .action)
    }

    /// The shelf on screen last, for a file dropped on the note.
    static weak var shelf: ShelfStore?

    static func hasFiles(_ board: NSPasteboard) -> Bool {
        board.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) || board.canReadObject(forClasses: [NSFilePromiseReceiver.self])
    }

    /// A drop, read from the drag itself while it's being let go: files, then files the app only
    /// promises to write (Photos, Mail, a browser's picture, the screenshot thumbnail), then
    /// whatever else it carries. Read later, a promise gives nothing and the app may have taken
    /// the rest back (user's report, 2026-12-25: a picture, "0 added"). `asks`: false outside a
    /// real drop, where macOS throws at the asking. No shelf: only `done` gets them (the drop ring).
    @discardableResult
    static func drop(_ board: NSPasteboard, into shelf: ShelfStore?, asks: Bool = true, then done: @escaping ([URL]) -> Void = { _ in }) -> Bool {
        let files = (board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? [])
            .filter { FileManager.default.fileExists(atPath: $0.path) }
        if !files.isEmpty { return collect([{ files }], into: shelf, then: done) }
        _ = folder
        let carried = (board.pasteboardItems ?? []).map(copied)
        let promises = !asks ? [] : board.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver] ?? []
        guard !promises.isEmpty else {
            return collect(carried.map { source in { [try await file(from: source)] } }, into: shelf, then: done)
        }
        return collect(promises.enumerated().map { index, promise in
            let coming = receive(promise)  // asked for now, while the drag is still on
            return {
                let files = await coming()
                if !files.isEmpty { return files }
                guard promises.count == carried.count else { throw Refusal(message: "couldn't add that: the app didn't hand it over") }
                return [try await file(from: carried[index])]
            }
        }, into: shelf, then: done)
    }

    /// Everything one dragged item carries, copied now.
    private static func copied(_ item: NSPasteboardItem) -> NSItemProvider {
        let provider = NSItemProvider()
        for type in item.types where UTType(type.rawValue) != nil && !type.rawValue.contains("promise") {
            guard let data = item.data(forType: type), !data.isEmpty else { continue }
            provider.registerDataRepresentation(forTypeIdentifier: type.rawValue, visibility: .all) { done in done(data, nil); return nil }
        }
        return provider
    }

    /// Asks for promised files, each into a folder of its own, so it keeps its name. Waits a
    /// minute at most (Photos may be fetching one from iCloud).
    private static func receive(_ promise: NSFilePromiseReceiver) -> () async -> [URL] {
        let inbox = folder.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
        let (arrivals, arrived) = AsyncStream<URL?>.makeStream()
        promise.receivePromisedFiles(atDestination: inbox, options: [:], operationQueue: OperationQueue()) { @Sendable url, error in
            if let error { Log.app.notice("Shelf drop: promised file: \(error.localizedDescription, privacy: .public)") }
            arrived.yield(error == nil ? url : nil)
        }
        let expected = max(promise.fileTypes.count, 1)
        return {
            let limit = Task { try await Task.sleep(for: .seconds(60)); arrived.finish() }
            defer { limit.cancel() }
            var files: [URL] = [], heard = 0
            for await file in arrivals {
                if let file, FileManager.default.fileExists(atPath: file.path) { files.append(file) }
                heard += 1
                if heard == expected { break }
            }
            return files
        }
    }

    /// Takes what was pasted: true when there was something to take (the work carries on after).
    static func take(_ providers: [NSItemProvider], into shelf: ShelfStore) -> Bool {
        collect(providers.map { provider in { [try await file(from: provider)] } }, into: shelf)
    }

    private static func collect(_ sources: [() async throws -> [URL]], into shelf: ShelfStore?, then done: @escaping ([URL]) -> Void = { _ in }) -> Bool {
        guard !sources.isEmpty else { return false }
        _ = folder  // made (and last session's emptied) before any file lands in it
        if shelf != nil { say?("adding…", .processing) }
        Task { @MainActor in
            var added: [URL] = []
            var refusal: String?
            for source in sources {
                do { added += try await source() } catch let error as Refusal {
                    refusal = error.message
                } catch {
                    refusal = "couldn't add that: \(error.localizedDescription)"
                }
            }
            shelf?.add(added)
            done(added)
            if shelf == nil, !added.isEmpty { return Log.app.notice("Drop ring: \(added.count, privacy: .public) taken") }
            if let first = added.first {
                say?(added.count == 1 ? "\(first.lastPathComponent) is on your Shelf ✓" : "\(added.count) files are on your Shelf ✓", .action)
            } else {
                say?(refusal ?? "couldn't add that", .error)
            }
            Log.app.notice("Shelf drop: \(added.count, privacy: .public) added, \(sources.count, privacy: .public) dragged")
            if let archive = added.first(where: FileActions.isArchive) {
                try? await Task.sleep(for: .seconds(1.4))  // after "added … ✓" has been read
                offerPeek?(archive)
            }
        }
        return true
    }

    /// One dragged item as a file on disk: the file itself, a promised or carried file, a web
    /// link downloaded, or text saved.
    static func file(from provider: NSItemProvider) async throws -> URL {
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier),
           let url = try? await fileURL(from: provider), FileManager.default.fileExists(atPath: url.path) {
            return url
        }
        // A file in the drag (promised, or carried as data): the picture first, then PDFs,
        // video, audio, anything that isn't text or a link, each tried until one works. A
        // browser offers several for one image, and the first was often its own drag type or
        // a web archive, so web images often added nothing (user's report, 2026-11-01).
        let offered = provider.registeredTypeIdentifiers.compactMap(UTType.init)
        // A web archive beside text or a link is only the page around it (Safari).
        let words = offered.contains { $0.conforms(to: .plainText) || $0.conforms(to: .url) }
        let files = offered.filter {
            $0.conforms(to: .data) && (!$0.conforms(to: .text) || $0.conforms(to: .vCard)) && !$0.conforms(to: .url)
                && !(words && ($0 == .webArchive || $0.conforms(to: .rtf) || $0.conforms(to: .flatRTFD)))
        }
        let rank: (UTType) -> Int = { type in
            if type.conforms(to: .image) { return 0 }
            if type.conforms(to: .pdf) || type.conforms(to: .movie) || type.conforms(to: .audio) { return 1 }
            if type.identifier.hasPrefix("dyn.") || type.identifier.contains("chromium") || type == .webArchive { return 3 }
            return 2
        }
        for type in files.sorted(by: { rank($0) < rank($1) }) {
            if let url = try? await copy(provider, type: type) { return url }
            if let url = try? await save(provider, type: type) { return url }  // carried as data, not a file
        }
        // Last, the picture itself (an image the browser hands over only as an image object).
        if provider.canLoadObject(ofClass: NSImage.self), let url = try? await savePicture(provider) { return url }
        if !files.isEmpty {
            Log.app.notice("Shelf drop: no file from \(provider.registeredTypeIdentifiers.joined(separator: ", "), privacy: .public)")
        }
        if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier),
           let link = try? await webURL(from: provider), let scheme = link.scheme?.lowercased(), scheme == "https" || scheme == "http" {
            // Kept as a link, with Save page on its tile; with Internet Mode on, a file it plainly leads to. Never the page by itself.
            if internetOn(), PageSaver.isFile(link), let file = try? await download(link) { return file }
            return try bookmark(link, named: provider.suggestedName)
        }
        if let text = await plainText(from: provider), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let name = text.split(whereSeparator: \.isNewline).first.map { String($0.prefix(40)) } ?? "text"
            let url = unique("\(name.replacingOccurrences(of: "/", with: "-")).txt")
            try text.write(to: url, atomically: true, encoding: .utf8)
            return url
        }
        // Formatted text with no plain text beside it (HTML).
        for type in offered where type.conforms(to: .text) {
            if let url = try? await save(provider, type: type) { return url }
        }
        Log.app.notice("Shelf drop: nothing usable in \(provider.registeredTypeIdentifiers.joined(separator: ", "), privacy: .public)")
        throw Refusal(message: "couldn't add that: the app didn't hand anything over")
    }

    /// Another app's text arrives as bytes, not a string: reading it as one always failed
    /// (user's report, 2026-12-25: "why only Finder files").
    private static func plainText(from provider: NSItemProvider) async -> String? {
        guard provider.canLoadObject(ofClass: NSString.self) else { return nil }
        return await withCheckedContinuation { done in
            _ = provider.loadObject(ofClass: NSString.self) { text, _ in done.resume(returning: text as? String) }
        }
    }

    /// A web link as a file that opens it (Finder's own kind).
    private static func bookmark(_ link: URL, named title: String?) throws -> URL {
        let name = (title ?? [link.host() ?? "link", link.lastPathComponent].filter { !$0.isEmpty && $0 != "/" }.joined(separator: " "))
            .replacingOccurrences(of: "/", with: "-")
        let url = unique("\(name.prefix(60)).webloc")
        try PropertyListSerialization.data(fromPropertyList: ["URL": link.absoluteString], format: .xml, options: 0).write(to: url)
        return url
    }

    private static func fileURL(from provider: NSItemProvider) async throws -> URL? {
        let item = try await provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier)
        if let data = item as? Data { return URL(dataRepresentation: data, relativeTo: nil) }
        return item as? URL
    }

    private static func webURL(from provider: NSItemProvider) async throws -> URL? {
        let item = try await provider.loadItem(forTypeIdentifier: UTType.url.identifier)
        if let data = item as? Data { return URL(dataRepresentation: data, relativeTo: nil) }
        return item as? URL
    }

    /// The provider writes its file somewhere temporary that's gone once it calls back: copy it out.
    /// The item's bytes for `type`, written to a file named from the drag.
    private static func save(_ provider: NSItemProvider, type: UTType) async throws -> URL {
        let suggested = provider.suggestedName
        let data: Data = try await withCheckedThrowingContinuation { continuation in
            _ = provider.loadDataRepresentation(forTypeIdentifier: type.identifier) { data, error in
                if let data, !data.isEmpty { continuation.resume(returning: data) } else {
                    continuation.resume(throwing: error ?? Refusal(message: "couldn't add that"))
                }
            }
        }
        var name = suggested ?? (type.conforms(to: .image) ? "picture" : "file")
        if (name as NSString).pathExtension.isEmpty { name += "." + (type.preferredFilenameExtension ?? "dat") }
        let target = unique(name)
        try data.write(to: target)
        return target
    }

    /// An image object as a PNG file.
    private static func savePicture(_ provider: NSItemProvider) async throws -> URL {
        let suggested = provider.suggestedName
        let png: Data = try await withCheckedThrowingContinuation { continuation in
            _ = provider.loadObject(ofClass: NSImage.self) { object, error in
                guard let image = object as? NSImage, let tiff = image.tiffRepresentation,
                      let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else {
                    continuation.resume(throwing: error ?? Refusal(message: "couldn't add that"))
                    return
                }
                continuation.resume(returning: png)
            }
        }
        let base = suggested.map { ($0 as NSString).deletingPathExtension } ?? "picture"
        let target = unique(base + ".png")
        try png.write(to: target)
        return target
    }

    private static func copy(_ provider: NSItemProvider, type: UTType) async throws -> URL {
        let suggested = provider.suggestedName
        return try await withCheckedThrowingContinuation { continuation in
            _ = provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { temporary, error in
                guard let temporary else {
                    continuation.resume(throwing: error ?? Refusal(message: "couldn't add that"))
                    return
                }
                var name = suggested ?? temporary.deletingPathExtension().lastPathComponent
                if (name as NSString).pathExtension.isEmpty {
                    name += "." + (temporary.pathExtension.isEmpty ? (type.preferredFilenameExtension ?? "dat") : temporary.pathExtension)
                }
                let target = unique(name)
                do {
                    try FileManager.default.copyItem(at: temporary, to: target)
                    continuation.resume(returning: target)
                } catch { continuation.resume(throwing: error) }
            }
        }
    }

    private static func download(_ link: URL) async throws -> URL {
        guard case .file(let temporary, let name) = try await PageVisit(mayGoOn: internetOn).download(link) else { throw Refusal(message: "couldn't add that") }
        let target = unique(name.isEmpty ? "download" : name)
        try FileManager.default.moveItem(at: temporary, to: target)
        return target
    }

    /// A free name in the shelf folder: "photo.jpg", then "photo 2.jpg"…
    nonisolated static func unique(_ name: String, in folder: URL = place) -> URL {
        let base = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
        var candidate = folder.appending(path: name)
        var n = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = folder.appending(path: ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)")
            n += 1
        }
        return candidate
    }
}
