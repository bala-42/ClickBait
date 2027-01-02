import AppKit
import ClickBaitCore
import Network
import SwiftUI
import Testing
import WebKit
@testable import ClickBait

/// A small web site on this Mac; remembers what was asked for.
private final class Site: @unchecked Sendable {
    typealias Answer = (status: Int, type: String, body: Data)
    private let listener: NWListener, queue = DispatchQueue(label: "site"), lock = NSLock()
    private var asked: [String] = []
    private let pages: [String: Answer]
    var paths: [String] { lock.withLock { asked } }

    init(_ pages: [String: Answer]) async throws {
        self.pages = pages
        listener = try NWListener(using: .tcp, on: .any)
        listener.newConnectionHandler = { [weak self] connection in
            guard let self else { return }
            connection.start(queue: queue)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, _, _ in
                let path = String(decoding: data ?? Data(), as: UTF8.self).split(separator: " ").dropFirst().first.map(String.init) ?? "/"
                self.lock.withLock { self.asked.append(path) }
                let (status, type, body) = self.pages[path] ?? (404, "text/plain", Data())
                let place = (300..<400).contains(status) ? "Location: \(String(decoding: body, as: UTF8.self))\r\n" : ""
                let head = "HTTP/1.1 \(status) X\r\nContent-Type: \(type)\r\n\(place)Content-Length: \(body.count)\r\nConnection: close\r\n\r\n"
                connection.send(content: Data(head.utf8) + body, completion: .contentProcessed { _ in connection.cancel() })
            }
        }
        await withCheckedContinuation { ready in
            listener.stateUpdateHandler = { if case .ready = $0 { ready.resume() } }
            listener.start(queue: queue)
        }
    }
    func url(_ path: String) -> URL { URL(string: "http://localhost:\(listener.port!.rawValue)\(path)")! }
    func stop() { listener.stateUpdateHandler = nil; listener.cancel() }
}

/// "Save page" (user's ask, 2027-01-01), against a site on this Mac: nothing goes online.
@MainActor
@Suite(.serialized)
struct PageSaverTests {
    private static let png = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 40, pixelsHigh: 30, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                              colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!.representation(using: .png, properties: [:])!
    private static let soup = """
    <html><head><title>Soup: the best</title><link rel=stylesheet href=/look.css></head><body><h1>Soup</h1><p id=late></p>
    <img id=a src=/small.png srcset="/big.png 2x, /small.png 1x"><div style="height:5000px"></div><img id=b loading=lazy src=/far.png>
    <iframe src=/frame.html></iframe><script src=/run.js></script></body></html>
    """
    private static func site(robots: (Int, String) = (200, "User-agent: *\nDisallow: /secret")) async throws -> Site {
        func text(_ body: String, _ type: String = "text/html") -> Site.Answer { (200, type + "; charset=utf-8", Data(body.utf8)) }
        return try await Site([
            "/robots.txt": (robots.0, "text/plain", Data(robots.1.utf8)), "/soup": text(soup), "/secret": text("<p>no</p>"), "/frame.html": text("<p>advert</p>"),
            "/look.css": text("h1 { color: rgb(1, 2, 3) }", "text/css"), "/run.js": text("document.getElementById('late').textContent = 'crème écrit'", "text/javascript"),
            "/small.png": (200, "image/png", png), "/big.png": (200, "image/png", png), "/far.png": (200, "image/png", png),
            "/moved": (302, "text/html", Data("/secret".utf8)), "/menu.pdf": (200, "application/pdf", Data("%PDF-1.4".utf8)),
        ])
    }
    private func saver() throws -> (PageSaver, UserDefaults) {
        let defaults = try #require(UserDefaults(suiteName: "PageSaverTests-\(UUID())"))
        return (PageSaver(folder: FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-pages/\(UUID())", directoryHint: .isDirectory), defaults: defaults), defaults)
    }

    @Test func aPageIsKeptWholeAndOpensOffline() async throws {
        let site = try await Self.site(), (saver, _) = try saver()
        let file = try await saver.save(site.url("/soup")) { true }
        site.stop()
        #expect(file.lastPathComponent == "Soup the best.webarchive" && site.paths.first == "/robots.txt")
        let archive = try #require(PropertyListSerialization.propertyList(from: Data(contentsOf: file), format: nil) as? [String: Any])
        let main = try #require(archive["WebMainResource"] as? [String: Any])
        let html = String(decoding: try #require(main["WebResourceData"] as? Data), as: UTF8.self)
        #expect(html.contains("crème écrit") && !html.contains("<script") && !html.contains("<iframe") && !html.contains("srcset"), "\(html.replacingOccurrences(of: "\n", with: " "))")
        #expect(archive["WebSubframeArchives"] == nil)
        let parts = (archive["WebSubresources"] as? [[String: Any]] ?? []).compactMap { $0["WebResourceURL"] as? String }.joined(separator: " ")
        #expect(parts.contains("look.css") && parts.contains("far.png") && !parts.contains("run.js"), "\(parts)")
        let picture = try #require(await PageSaver.picture(in: file))
        #expect(picture.size.width >= 1200)

        // The site is gone: what shows now is what was kept.
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 800, height: 600))
        web.loadFileURL(file, allowingReadAccessTo: file)
        var read: [String] = []
        for _ in 0..<50 where read.first != "crème écrit" || web.isLoading {
            try await Task.sleep(for: .milliseconds(100))
            read = (try? await web.evaluateJavaScript("[late.textContent, String(a.naturalWidth), String(b.naturalWidth), getComputedStyle(document.querySelector('h1')).color]", contentWorld: .defaultClient) as? [String]) ?? []
        }
        #expect(read == ["crème écrit", "40", "40", "rgb(1, 2, 3)"], "\(read)")
    }

    @Test func theSitesRulesAlwaysCount() async throws {
        let (saver, _) = try saver()
        func refused(_ path: String, robots: (Int, String) = (200, "User-agent: *\nDisallow: /secret")) async throws -> (String?, [String]) {
            let site = try await Self.site(robots: robots)
            defer { site.stop() }
            do { _ = try await saver.save(site.url(path)) { true }; return (nil, site.paths) } catch { return ((error as? PageVisit.Refusal)?.message, site.paths) }
        }
        let secret = try await refused("/secret"), moved = try await refused("/moved"), down = try await refused("/soup", robots: (503, "")), gone = try await refused("/nothing")
        #expect(secret.0?.contains("asks not to be copied") == true && secret.1 == ["/robots.txt"])
        #expect(moved.0?.contains("asks not to be copied") == true && !moved.1.contains("/secret"))
        #expect(down.0?.contains("rules couldn't be read") == true && down.1 == ["/robots.txt"])
        #expect(gone.0?.contains("isn't there any more") == true)
    }

    @Test func aLinkToAFileKeepsTheFile() async throws {
        let site = try await Self.site(robots: (404, "")), (saver, _) = try saver()
        defer { site.stop() }
        let file = try await saver.save(site.url("/menu.pdf")) { true }
        let kept = try Data(contentsOf: file)
        #expect(file.lastPathComponent == "menu.pdf" && kept == Data("%PDF-1.4".utf8))
        #expect(PageSaver.isFile(URL(string: "https://a.com/x.pdf")!) && PageSaver.isFile(URL(string: "https://a.com/x.PNG")!))
        for page in ["https://a.com", "https://a.com/x", "https://a.com/x.html", "https://a.com/x.php"] { #expect(!PageSaver.isFile(URL(string: page)!), "\(page)") }
    }

    @Test func offlineItAsksFirstAndStopsWhenSwitchedOff() async throws {
        let site = try await Self.site(), (saver, _) = try saver(), internet = InternetMode(), link = site.url("/soup")
        defer { site.stop() }
        saver.internet = internet
        var questions = 0
        saver.ask = { _, done in questions += 1; done(false) }
        saver.press(link)
        #expect(questions == 1 && !internet.isOn && saver.links.isEmpty && saver.words(link) == "Save page")
        await #expect(throws: PageVisit.Refusal.self) { _ = try await saver.save(link) { false } }
        #expect(!site.paths.contains("/soup.webarchive"))

        let shelf = ShelfStore(), tile = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).webloc")
        try PropertyListSerialization.data(fromPropertyList: ["URL": link.absoluteString], format: .xml, options: 0).write(to: tile)
        #expect(PageSaver.link(in: tile) == link)
        saver.shelf = shelf
        shelf.add([tile, URL(fileURLWithPath: "/etc/hosts")])
        saver.ask = { _, done in done(true) }
        saver.save(link, tile: tile)
        #expect(internet.isOn && saver.words(link) == "Saving…")
        for _ in 0..<150 where saver.words(link) == "Saving…" { try await Task.sleep(for: .milliseconds(100)) }
        #expect(saver.words(link) == "Open page" && shelf.files.map(\.pathExtension) == ["webarchive", ""])
    }

    @Test func savedPagesComeBackToTheShelf() throws {
        let (saver, defaults) = try saver(), folder = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-pages/\(UUID())", directoryHint: .isDirectory)
        _ = saver
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let page = folder.appending(path: "Soup.webarchive"), gone = folder.appending(path: "Gone.webarchive")
        for file in [page, gone] { try Data("x".utf8).write(to: file) }
        let first = ShelfStore()
        PageSaver(folder: folder, defaults: defaults).keep(on: first)
        first.add([page, gone, URL(fileURLWithPath: "/etc/hosts")])
        try FileManager.default.removeItem(at: gone)
        let second = ShelfStore()
        PageSaver(folder: folder, defaults: defaults).keep(on: second)
        #expect(second.files.map(\.lastPathComponent) == ["Soup.webarchive"])
        second.removeAll()
        let third = ShelfStore()
        PageSaver(folder: folder, defaults: defaults).keep(on: third)
        #expect(third.files.isEmpty && FileManager.default.fileExists(atPath: page.path))
    }

    /// What a browser drags for a link, an attachment and a linked picture, and what the ring makes of it.
    @Test func theRingKnowsALink() throws {
        func item(_ parts: [String: String]) -> NSPasteboardItem {
            let item = NSPasteboardItem()
            for (type, words) in parts { item.setString(words, forType: .init(type)) }
            return item
        }
        let address = "https://example.com/soup", promise = "com.apple.pasteboard.promised-file-content-type"
        #expect(DropRingController.kind(of: item(["public.url": address, "public.utf8-plain-text": "Soup"])) == .link)
        #expect(DropRingController.kind(of: item(["public.url": address, promise: "com.apple.web-internet-location"])) == .link)
        #expect(DropRingController.kind(of: item(["public.utf8-plain-text": address])) == .link)
        #expect(DropRingController.kind(of: item(["public.utf8-plain-text": "see \(address)"])) == .text)
        #expect(DropRingController.kind(of: item(["public.url": address, promise: "org.openxmlformats.wordprocessingml.document"])) == .other)
        #expect(DropRingController.kind(of: item(["public.url": address, promise: "public.jpeg"])) == .image)
        #expect(DropRingController.kind(of: URL(fileURLWithPath: "/x/Soup.webarchive")) == .page)
    }

    /// A real page, over the internet: `TEST_RUNNER_CLICKBAIT_LIVE_WEB=1`.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["CLICKBAIT_LIVE_WEB"] != nil)) func aRealPage() async throws {
        let (saver, _) = try saver(), start = ContinuousClock.now
        let file = try await saver.save(try #require(URL(string: "https://en.wikipedia.org/wiki/Soup"))) { true }
        let size = try Data(contentsOf: file).count
        print("LIVE", file.lastPathComponent, size, ContinuousClock.now - start)
        #expect(file.lastPathComponent.hasPrefix("Soup") && size > 200_000)
        let picture = try #require(await PageSaver.picture(in: file)?.tiffRepresentation.flatMap { NSBitmapImageRep(data: $0) })
        try #require(picture.representation(using: .png, properties: [:])).write(to: FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-notch/page-live.png"))
        await #expect(throws: PageVisit.Refusal.self) { _ = try await saver.save(try #require(URL(string: "https://en.wikipedia.org/wiki/Special:Search?search=soup"))) { true } }
    }

    /// To look at: `ClickBaitTests-notch/page-*.png`.
    @Test func howTheButtonsLook() async throws {
        let site = try await Self.site(), (saver, _) = try saver()
        defer { site.stop() }
        let page = try await saver.save(site.url("/soup")) { true }
        let tile = FileManager.default.temporaryDirectory.appending(path: "example.com soup.webloc")
        try PropertyListSerialization.data(fromPropertyList: ["URL": "https://example.com/soup"], format: .xml, options: 0).write(to: tile)
        let history = ClipboardHistory(folder: FileManager.default.temporaryDirectory.appending(path: "\(UUID())"), board: NSPasteboard(name: .init("PageSaverTests")))
        history.copyIn("https://example.com/recipes/a-very-long-address-for-one-bowl-of-tomato-soup?serves=4")
        history.copyIn("Buy oat milk")
        let ring = DropRingController.Model(), side = 2 * (DropRing.farthest + 15)
        (ring.drag, ring.open, ring.target) = (.init([.link]), true, .option(.savePage))
        let views: [(String, AnyView, CGSize)] = [
            ("ring", AnyView(DropRingView(model: ring)), CGSize(width: side, height: side)),
            ("shelf", AnyView(VStack(spacing: 16) { ShelfActions(files: [tile]); ShelfActions(files: [page]) }.padding(12)), CGSize(width: 370, height: 150)),
            ("clipboard", AnyView(ClipboardPage(history: history).padding(16)), CGSize(width: 640, height: 200)),
        ]
        let folder = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-notch")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (name, view, size) in views {
            let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height).background(Paper.warm))
            host.frame = CGRect(origin: .zero, size: size)
            let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: .aqua)  // as the cards are
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(200))
            let image = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: image)
            try #require(image.representation(using: .png, properties: [:])).write(to: folder.appending(path: "page-\(name).png"))
        }
    }
}

private extension ClipboardHistory {
    func copyIn(_ text: String) {
        let board = NSPasteboard(name: .init("PageSaverTests"))
        board.clearContents()
        board.setString(text, forType: .string)
        check()
    }
}
