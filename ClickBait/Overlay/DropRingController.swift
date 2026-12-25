import AppKit
import AVFoundation
import ClickBaitCore
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

/// The drop ring at the companion (user's ask, 2026-12-26; `DropRing` has its geometry): shake while
/// dragging something and it opens round the pointer; let go on an option to do it there and then,
/// on the Shelf's or in the centre to keep it in Inventory, anywhere else for nothing.
@MainActor
final class DropRingController {
    @MainActor @Observable
    final class Model {
        var kinds: [DropRing.Kind] = []
        var count = 1
        /// The largest file's size; nil when the app hasn't written it yet.
        var largest: Int64?
        var target: DropRing.Target?
        var open = false
        /// Dropped: the colour runs once round the ring.
        var dropped = false

        var options: [DropRing.Option] { DropRing.options(for: kinds) }
        var choices: [String] { (target?.option).map(choices) ?? [] }
        func choices(of option: DropRing.Option) -> [String] {
            switch option {
            case .moveTo: DropRingController.places.map(\.name) + ["Choose…"]
            case .convert: DropRing.formats(for: kinds).map { $0.rawValue.uppercased() }
            case .shrink: DropRing.sizes(for: kinds, largest: largest).map { "\($0) MB" }
            default: []
            }
        }
    }

    static let places: [(name: String, place: Place)] = [("Desktop", .desktop), ("Documents", .documents), ("Downloads", .downloads)]
    private static let side = 2 * (DropRing.choicesTo + 15)

    private let model = Model()
    private let shelf: ShelfStore
    private let overlay: OverlayController
    private let confirm: ConfirmController
    /// Lookup, with these files to ask about.
    private let ask: ([URL]) -> Void
    /// Not while the notch is open: Inventory is right there.
    private let allowed: () -> Bool
    private var panel: NSPanel?
    private lazy var veil = Self.makeVeil(model)
    private var monitors: [Any] = []
    private var shake = ShakeDetector(leg: DropRing.shakeLeg)
    /// The drag pasteboard as it was at the press: a new count means something is being dragged.
    private var atPress = NSPasteboard(name: .drag).changeCount
    private var watch: Task<Void, Never>?

    init(shelf: ShelfStore, overlay: OverlayController, confirm: ConfirmController, allowed: @escaping () -> Bool, ask: @escaping ([URL]) -> Void) {
        (self.shelf, self.overlay, self.confirm, self.allowed, self.ask) = (shelf, overlay, confirm, allowed, ask)
    }

    func start() {
        guard monitors.isEmpty else { return }
        let seen: (NSEvent) -> Void = { [weak self] event in MainActor.assumeIsolated { self?.seen(event) } }
        let events: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseDragged]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: events, handler: seen) { monitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: events, handler: { seen($0); return $0 }) { monitors.append(local) }
    }

    private func seen(_ event: NSEvent) {
        if event.type == .leftMouseDown {
            atPress = NSPasteboard(name: .drag).changeCount
            shake.reset()
        } else if model.open {
            // Where the pointer is, whether or not the drag has reached the ring.
            guard let frame = panel?.frame else { return }
            let pointer = NSEvent.mouseLocation
            _ = move(to: CGPoint(x: pointer.x - frame.minX, y: pointer.y - frame.minY))
        } else if shake.add(x: NSEvent.mouseLocation.x, at: event.timestamp) {
            guard NSPasteboard(name: .drag).changeCount != atPress else { return Log.app.notice("Drop ring: a shake with nothing dragged") }
            if allowed() { show() }
        }
    }

    // MARK: Showing

    private func show() {
        let pointer = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(pointer, $0.frame, false) })?.visibleFrame else { return }
        let middle = DropRing.place(x: pointer.x, y: pointer.y, on: Rect(x: screen.minX, y: screen.minY, width: screen.width, height: screen.height))
        let panel = self.panel ?? makePanel()
        self.panel = panel
        (model.target, model.dropped, model.kinds, model.count) = (nil, false, [], 1)
        model.largest = nil
        panel.setFrameOrigin(CGPoint(x: middle.x - Self.side / 2, y: middle.y - Self.side / 2))
        panel.orderFrontRegardless()
        veil.setFrameOrigin(panel.frame.origin)
        veil.orderFrontRegardless()
        overlay.setRingOpen(true)
        withAnimation(Self.motion) { model.open = true }
        // A drag let go outside the ring tells it nothing: the button coming up does.
        watch?.cancel()
        watch = Task { [weak self] in
            while !Task.isCancelled, NSEvent.pressedMouseButtons & 1 != 0 { try? await Task.sleep(for: .milliseconds(80)) }
            try? await Task.sleep(for: .milliseconds(250))  // a drop here comes first
            guard !Task.isCancelled, let self, !model.dropped else { return }
            if let target = model.target { Log.app.notice("Drop ring: let go on \(String(describing: target), privacy: .public), but no drop came") }
            close()
        }
        Log.app.notice("Drop ring: open")
    }

    private func close() {
        guard model.open else { return }
        watch?.cancel()
        withAnimation(Self.motion) { model.open = false; model.target = nil }
        overlay.setRingOpen(false)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(NotchPanel.foldTime))
            guard let self, !model.open else { return }
            panel?.orderOut(nil)
            veil.orderOut(nil)
        }
    }

    private static var motion: Animation? { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : Look.Motion.open }

    /// The ring once more, over what's dragged and partly see-through: the file looks 40 % solid and
    /// is otherwise just as macOS draws it (user's ask, 2026-12-26: "it must not change"). Drags
    /// and clicks go through it to the ring.
    static func makeVeil(_ model: Model) -> NSPanel {
        let veil = OverlayController.makePanel(frame: CGRect(x: 0, y: 0, width: side, height: side))
        veil.contentView = NSHostingView(rootView: DropRingView(model: model).accessibilityHidden(true))
        veil.alphaValue = 0.6
        return veil
    }

    private func makePanel() -> NSPanel {
        let panel = OverlayController.makePanel(frame: CGRect(x: 0, y: 0, width: Self.side, height: Self.side))
        panel.ignoresMouseEvents = false
        panel.level = WindowLayers.dropRing
        let catcher = RingCatcher(frame: CGRect(x: 0, y: 0, width: Self.side, height: Self.side))
        catcher.addSubview({ let host = NSHostingView(rootView: DropRingView(model: model)); host.frame = catcher.bounds; return host }())
        catcher.entered = { [weak self] in self?.read($0) }
        catcher.moved = { [weak self] in self?.move(to: $0) ?? false }
        catcher.dropped = { [weak self] in self?.drop($0) ?? false }
        catcher.ended = { [weak self] in if self?.model.dropped == false { self?.close() } }
        panel.contentView = catcher
        return panel
    }

    // MARK: The drag

    private func read(_ board: NSPasteboard) {
        let files = Self.files(on: board)
        model.largest = files.compactMap { (try? $0.resourceValues(forKeys: [.fileSizeKey]))?.fileSize }.max().map(Int64.init)
        if files.isEmpty {
            model.kinds = (board.pasteboardItems ?? []).compactMap(Self.kind)
            model.count = max(board.pasteboardItems?.count ?? 1, 1)
        } else {
            (model.kinds, model.count) = (files.map { DropRing.Kind.of($0.path, archives: FileActions.archiveExtensions) }, files.count)
        }
        Log.app.notice("Drop ring: got the drag, \(self.model.count, privacy: .public) of \(String(describing: self.model.kinds), privacy: .public)")
    }

    /// What an app that drags no file has in hand: what it promises to write (Photos, Mail, a
    /// browser), else the picture, words or link it carries.
    static func kind(of item: NSPasteboardItem) -> DropRing.Kind? {
        let promised = item.string(forType: .init("com.apple.pasteboard.promised-file-content-type")).flatMap { UTType($0) }
        let types = promised.map { [$0] } ?? item.types.compactMap { UTType($0.rawValue) }
        if types.contains(where: { $0.conforms(to: .image) }) { return .image }
        if types.contains(where: { $0.conforms(to: .movie) }) { return .video }
        if types.contains(where: { $0.conforms(to: .pdf) }) { return .pdf }
        if promised != nil { return types.contains { $0.conforms(to: .archive) } ? .archive : .other }
        return types.contains { $0.conforms(to: .text) || $0.conforms(to: .url) } ? .text : .other
    }

    /// True over somewhere to let go.
    private func move(to point: CGPoint) -> Bool {
        guard model.open, !model.dropped else { return false }
        let target = DropRing.target(x: point.x - Self.side / 2, y: point.y - Self.side / 2, options: model.options,
                                     open: model.target?.option, choices: model.choices.count)
        if target != model.target {
            withAnimation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .easeOut(duration: 0.12)) { model.target = target }
        }
        return target != nil
    }

    private static func files(on board: NSPasteboard) -> [URL] {
        (board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? [])
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    private func drop(_ board: NSPasteboard) -> Bool {
        guard let target = model.target else { return false }
        let formats = DropRing.formats(for: model.kinds), sizes = DropRing.sizes(for: model.kinds, largest: model.largest)
        if target.option != .ask { overlay.showRingDone(for: .seconds(6)) }
        // Dragged words and links are copied as they are, not as a file made of them.
        if model.kinds == [.text], target == .option(.copy),
           let words = board.string(forType: .string) ?? board.string(forType: .URL) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(words, forType: .string)
            overlay.showJobResult("copied the words ✓", tone: .action, force: true)
            finish()
            return true
        }
        let taken = ShelfDrop.drop(board, into: nil) { [weak self] files in
            guard let self, !files.isEmpty else { return }
            switch target {
            case .option(let option): act(option, choice: nil, formats: formats, sizes: sizes, on: files)
            case .choice(let option, let choice): act(option, choice: choice, formats: formats, sizes: sizes, on: files)
            }
        }
        guard taken else { return false }
        finish()
        return true
    }

    /// The colour runs round, then the ring closes into the companion.
    private func finish() {
        withAnimation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .easeInOut(duration: 0.35)) { model.dropped = true }
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            self?.close()
        }
    }

    /// Files an app handed over one by one are each in a folder of their own; Zip needs one.
    private static func together(_ files: [URL]) -> [URL] {
        guard Set(files.map { $0.deletingLastPathComponent() }).count > 1,
              files.allSatisfy({ $0.path.hasPrefix(ShelfDrop.folder.path + "/") }) else { return files }
        let folder = ShelfDrop.folder.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let moved = FileActions.move(files, to: folder).moved.map(\.to)
        return moved.count == files.count ? moved : files
    }

    // MARK: The options

    private func act(_ option: DropRing.Option, choice: Int?, formats: [FileFormat], sizes: [Int], on files: [URL]) {
        Log.app.notice("Drop ring: \(String(describing: option), privacy: .public), \(files.count, privacy: .public) file(s)")
        switch option {
        case .shelf:
            shelf.add(files)
            overlay.peel(tone: .action)  // up into the notch
            overlay.showJobResult(files.count == 1 ? "\(files[0].lastPathComponent) is on your Shelf ✓" : "\(files.count) files are on your Shelf ✓", tone: .action, force: true)
        case .airDrop:
            shelf.airDrop.send(files)
            overlay.showJobResult("pick who to AirDrop to", tone: .action, force: true)
        case .copy: ShelfDrop.copy(files)
        case .zip: ShelfDrop.runAction?(ActionRequest(name: files.allSatisfy(FileActions.isArchive) ? "extract" : "compress"), Self.together(files))
        case .shrink:
            let size = choice.flatMap { sizes.indices.contains($0) ? String(sizes[$0] * 1_000_000) : nil }
            ShelfDrop.runAction?(ActionRequest(name: "shrink", argument: size), files)
        case .convert:
            guard let format = formats.indices.contains(choice ?? 0) ? formats[choice ?? 0] : nil else { return }
            ShelfDrop.runAction?(ActionRequest(name: "convert", argument: format.rawValue), files)
        case .copyText: copyText(of: files)
        case .ask: ask(files)
        case .moveTo:
            if let choice, Self.places.indices.contains(choice) {
                guard let folder = try? Places.url(for: Self.places[choice].place) else { return overlay.showJobResult("couldn't find that folder", tone: .error, force: true) }
                move(files, to: folder)
            } else {
                let chooser = NSOpenPanel()
                (chooser.canChooseFiles, chooser.canChooseDirectories, chooser.canCreateDirectories) = (false, true, true)
                chooser.prompt = "Move"
                chooser.openFromNotch { [weak self] in if let folder = $0.first { self?.move(files, to: folder) } }
            }
        }
    }

    private func move(_ files: [URL], to folder: URL) {
        Task {
            let work = Task.detached(priority: .userInitiated) { () -> (moved: [(from: URL, to: URL)], problem: String?) in FileActions.move(files, to: folder) }
            let (moved, problem) = await work.value
            for file in moved { shelf.remove(file.from) }
            let name = FileManager.default.displayName(atPath: folder.path)
            guard !moved.isEmpty else { return overlay.showJobResult(problem ?? "already in \(name)", tone: problem == nil ? .action : .error, force: true) }
            let what = moved.count == 1 ? moved[0].to.lastPathComponent : "\(moved.count) files"
            let short = moved.count < files.count ? ", \(files.count - moved.count) stayed" : ""
            overlay.showRingDone(for: .seconds(8))  // as long as Undo is there
            let below = overlay.companionTopLeft
            confirm.show("Moved \(what) to \(name)\(short) ✓", at: CGPoint(x: below.x, y: below.y - 30), confirm: "Undo", cancel: "OK",
                         hint: nil, waitTime: .seconds(8)) { [weak self] undo in
                guard undo else { return }
                let back = FileActions.putBack(moved)
                self?.overlay.showJobResult(back == moved.count ? "put back ✓" : "put back \(back) of \(moved.count)", tone: back == moved.count ? .action : .error, force: true)
            }
        }
    }

    private func copyText(of files: [URL]) {
        overlay.showJobResult("reading…", tone: .action, force: true)
        Task {
            var parts: [String] = []
            for file in files { parts.append(await FileText.read(file)) }
            let text = parts.filter { !$0.isEmpty }.joined(separator: "\n\n")
            guard !text.isEmpty else { return overlay.showJobResult("no words in there", tone: .error, force: true) }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            overlay.showJobResult("copied the words ✓", tone: .action, force: true)
        }
    }
}

/// The words in a file: a PDF's own, a scan's or a picture's read by Vision, a text file's, an
/// archive's list of files.
enum FileText {
    /// shortcut: a scanned PDF's first 10 pages; read them as a dock job if longer ones matter.
    private static let scannedPages = 10

    static func read(_ file: URL) async -> String {
        if file.pathExtension.lowercased() == "pdf" {
            guard let document = PDFDocument(url: file) else { return "" }
            if let own = document.string?.trimmingCharacters(in: .whitespacesAndNewlines), !own.isEmpty { return own }
            var pages: [String] = []
            for index in 0..<min(document.pageCount, scannedPages) {
                guard let page = document.page(at: index) else { continue }
                let bounds = page.bounds(for: .mediaBox)
                let picture = page.thumbnail(of: CGSize(width: bounds.width * 2, height: bounds.height * 2), for: .mediaBox)
                if let image = picture.cgImage(forProposedRect: nil, context: nil, hints: nil) { pages.append(await words(in: image)) }
            }
            return pages.filter { !$0.isEmpty }.joined(separator: "\n\n")
        }
        if SmartSearch.Kind.of(file.path) == .image {
            guard let image = picture(file, side: 4096) else { return "" }
            return await words(in: image)
        }
        if FileActions.isArchive(file) { return FileActions.listed(file) }
        if let text = try? NSAttributedString(url: file, options: [:], documentAttributes: nil) { return text.string }
        return ""
    }

    /// A picture, or a video's frame a third of the way in.
    static func look(_ file: URL, side: Int) async -> CGImage? {
        guard SmartSearch.Kind.of(file.path) == .video else { return picture(file, side: side) }
        let asset = AVURLAsset(url: file), generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: side, height: side)
        let length = (try? await asset.load(.duration).seconds) ?? 0
        return try? await generator.image(at: CMTime(seconds: length / 3, preferredTimescale: 600)).image
    }

    /// Turned the right way up, no larger than `side`.
    static func picture(_ file: URL, side: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                                               kCGImageSourceThumbnailMaxPixelSize: side] as CFDictionary)
    }

    private static func words(in image: CGImage) async -> String {
        await TextReader.read(image).map(\.text).joined(separator: "\n")
    }
}

/// Takes the drag for the ring; what's drawn sits in it.
private final class RingCatcher: NSView {
    var entered: (NSPasteboard) -> Void = { _ in }
    var moved: (CGPoint) -> Bool = { _ in false }
    var dropped: (NSPasteboard) -> Bool = { _ in false }
    var ended: () -> Void = {}

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes(DropCatcherView.types)
    }

    required init?(coder: NSCoder) { fatalError("not from a nib") }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        entered(sender.draggingPasteboard)
        return draggingUpdated(sender)
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        guard moved(convert(sender.draggingLocation, from: nil)) else { return [] }
        let allowed = sender.draggingSourceOperationMask
        return [.copy, .generic, .link].first { allowed.contains($0) } ?? allowed.intersection(.private)
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) { _ = moved(CGPoint(x: -10_000, y: 0)) }
    override func draggingEnded(_ sender: any NSDraggingInfo) { ended() }
    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool { dropped(sender.draggingPasteboard) }
}
