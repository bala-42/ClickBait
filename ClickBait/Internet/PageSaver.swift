import AppKit
import ClickBaitCore
import Observation
import UniformTypeIdentifiers

/// "Save page" on a link, in the drop ring, Inventory and Clipboard (user's ask, 2027-01-01). Only on a click, only with Internet Mode on (it
/// offers to turn it on), and only where the site's robots.txt allows. Pages are kept on this Mac, on the Shelf until taken off it.
@MainActor @Observable
final class PageSaver {
    static let shared = PageSaver()
    enum Progress: Equatable { case saving, saved(URL) }
    private(set) var links: [URL: Progress] = [:]
    /// Set by the notch and the app delegate.
    @ObservationIgnored weak var internet: InternetMode?
    @ObservationIgnored weak var shelf: ShelfStore?
    /// A yes-or-no card by the companion.
    @ObservationIgnored var ask: (String, @escaping (Bool) -> Void) -> Void = { _, done in done(false) }

    private let folder: URL, defaults: UserDefaults
    private static let onShelf = "pagesOnShelf"
    /// Tests have their own.
    private static let place = NSClassFromString("XCTestCase") == nil
        ? URL.applicationSupportDirectory.appending(path: "ClickBait/Pages", directoryHint: .isDirectory)
        : FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-pages", directoryHint: .isDirectory)

    init(folder: URL = PageSaver.place, defaults: UserDefaults = .standard) { (self.folder, self.defaults) = (folder, defaults) }

    /// The button's words for `link`.
    func words(_ link: URL) -> String {
        switch progress(link) {
        case nil: "Save page"
        case .saving: "Saving…"
        case .saved: "Open page"
        }
    }

    private func progress(_ link: URL) -> Progress? {
        if case .saved(let file) = links[link], !FileManager.default.fileExists(atPath: file.path) { return nil }
        return links[link]
    }

    /// Clipboard's button: saves it, then opens what was saved.
    func press(_ link: URL) {
        if case .saved(let file) = progress(link) { NSWorkspace.shared.open(file) } else { save(link) }
    }

    /// The ring's and the Shelf's action. `tile`: the link's file on the Shelf; the page takes its place.
    func save(_ link: URL, tile: URL? = nil) {
        switch progress(link) {
        case .saving: return
        case .saved(let file): land(file, on: tile)
        case nil:
            guard let internet else { return }
            if internet.isOn { return start(link, tile, internet) }
            ask("turn on Internet Mode and save this page?") { [weak self] yes in
                guard yes else { return }
                if !internet.isOn { internet.toggle() }
                self?.start(link, tile, internet)
            }
        }
    }

    private func start(_ link: URL, _ tile: URL?, _ internet: InternetMode) {
        guard progress(link) == nil else { return }
        links[link] = .saving
        internet.record((link.host() ?? "") + link.path())
        ShelfDrop.say?("saving the page…", .processing)
        Task {
            do {
                let file = try await save(link) { internet.isOn }
                links[link] = .saved(file)
                land(file, on: tile)
                Log.app.notice("Page saved")
            } catch {
                links[link] = nil
                let why = (error as? PageVisit.Refusal)?.message ?? "couldn't save it: \(error.localizedDescription)"
                ShelfDrop.say?(why, .error)
                Log.app.notice("Page not saved: \(why, privacy: .private)")
            }
        }
    }

    private func land(_ file: URL, on tile: URL?) {
        if let tile { shelf?.replace(tile, with: file) } else { shelf?.add([file]) }
        ShelfDrop.say?("\(file.deletingPathExtension().lastPathComponent) is on your Shelf ✓", .action)
    }

    func save(_ link: URL, mayGoOn: @escaping () -> Bool) async throws -> URL {
        let found = try await PageVisit(mayGoOn: mayGoOn).save(link)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        switch found {
        case .page(let data, let title):
            let file = ShelfDrop.unique(PageLink.fileName(title: title, host: link.host() ?? "page") + ".webarchive", in: folder)
            try data.write(to: file, options: .atomic)
            return file
        case .file(let temporary, let name):
            let file = ShelfDrop.unique(name.isEmpty ? "download" : name.replacingOccurrences(of: "/", with: "-"), in: folder)
            try FileManager.default.moveItem(at: temporary, to: file)
            return file
        }
    }

    // MARK: Between launches

    /// The Shelf empties when Deckhand quits, but not of saved pages.
    func keep(on shelf: ShelfStore) {
        self.shelf = shelf
        shelf.add((defaults.stringArray(forKey: Self.onShelf) ?? []).map { folder.appending(path: $0) }.filter { FileManager.default.fileExists(atPath: $0.path) })
        shelf.changed = { [folder, defaults] files in
            defaults.set(files.filter { $0.deletingLastPathComponent().standardizedFileURL.path == folder.standardizedFileURL.path }.map(\.lastPathComponent), forKey: Self.onShelf)
        }
    }

    /// Every page saved, on the Shelf or not, to look through or delete.
    func reveal() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(folder)
    }

    // MARK: What's in a file

    /// The link a link's file opens (`.webloc`).
    static func link(in file: URL) -> URL? {
        guard file.pathExtension.lowercased() == "webloc", let data = try? Data(contentsOf: file),
              let link = (try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])?["URL"] as? String else { return nil }
        return PageLink.only(in: link)
    }

    nonisolated static func isPage(_ file: URL) -> Bool { file.pathExtension.lowercased() == "webarchive" }

    /// The picture kept in a saved page; none in a Web Archive from elsewhere. Nothing is fetched.
    nonisolated static func picture(in page: URL) async -> NSImage? {
        guard isPage(page) else { return nil }
        let data = await Task.detached(priority: .userInitiated) { () -> Data? in
            guard let data = try? Data(contentsOf: page, options: .mappedIfSafe) else { return nil }
            return (try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])?[PageVisit.pictureKey] as? Data
        }.value
        return data.flatMap { NSImage(data: $0) }
    }

    /// Whether a dropped link leads to a file by its name (a picture, a PDF), not to a page.
    static func isFile(_ link: URL) -> Bool {
        guard !link.pathExtension.isEmpty, let type = UTType(filenameExtension: link.pathExtension) else { return false }
        return !type.isDynamic && type.conforms(to: .data) && !type.conforms(to: .text) && !type.conforms(to: .executable)
    }
}
