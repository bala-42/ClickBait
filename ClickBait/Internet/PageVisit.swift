import AppKit
import ClickBaitCore
import WebKit

/// One visit to a web page to keep a copy of it (user's ask, 2027-01-01): the site's robots.txt first, always; then the page as a
/// reader sees it, in a browser of its own with no cookies, sign-ins or memory. What's kept is its text, layout and pictures, in
/// one Web Archive that runs nothing, with a picture of it inside for previews that never go online.
@MainActor
final class PageVisit: NSObject, WKNavigationDelegate {
    struct Refusal: Error { let message: String }
    enum Found {
        case page(Data, title: String)
        /// The link was to a file: here it is, somewhere temporary.
        case file(URL, name: String)
    }

    /// The picture's place in the archive; Safari passes over it.
    nonisolated static let pictureKey = "DeckhandPicture"
    private static let size = CGSize(width: 1200, height: 1500), tallest: CGFloat = 12_000, most = 100_000_000
    private static let patience: TimeInterval = 30

    private let mayGoOn: () -> Bool
    private var problem: Refusal?, file: URL?, arrived = false, finished = false, reading = false
    private var checked: [URL: RobotsRules] = [:]

    /// `mayGoOn`: whether Internet Mode is still on; off, the visit stops.
    init(mayGoOn: @escaping () -> Bool) { self.mayGoOn = mayGoOn }

    func save(_ link: URL) async throws -> Found {
        try await check(link)
        let setup = WKWebViewConfiguration()
        setup.websiteDataStore = .nonPersistent()
        setup.mediaTypesRequiringUserActionForPlayback = .all
        setup.applicationNameForUserAgent = "Version/26.0 Safari/605.1.15 ClickBait/0.1"
        let web = WKWebView(frame: CGRect(origin: .zero, size: Self.size), configuration: setup)
        web.navigationDelegate = self
        defer { web.stopLoading(); web.navigationDelegate = nil }
        web.load(URLRequest(url: link))
        try await wait(Self.patience) { self.finished || self.file != nil }
        if let file { return try await download(file) }
        guard arrived else { throw Refusal(message: "couldn't save it: the page didn't answer") }

        // Tall enough for all of it: pictures further down load when they come into view.
        let height = (try? await web.evaluateJavaScript("document.documentElement.scrollHeight", contentWorld: .defaultClient) as? Double) ?? 0
        web.setFrameSize(CGSize(width: Self.size.width, height: min(max(height, Self.size.height), Self.tallest)))
        _ = try? await web.evaluateJavaScript("for (const i of document.images) i.loading = 'eager'; true", contentWorld: .defaultClient)
        try await wait(1.5) { false }
        try await wait(5) { !web.isLoading }

        reading = true
        guard let words = try await web.evaluateJavaScript(Self.still, contentWorld: .defaultClient) as? [String], words.count == 2 else {
            throw Refusal(message: "couldn't save it: the page wouldn't be read")
        }
        let look = WKSnapshotConfiguration()
        look.rect = CGRect(origin: .zero, size: Self.size)
        let picture = try? await web.takeSnapshot(configuration: look)
        let raw = try await withCheckedThrowingContinuation { done in web.createWebArchiveData { done.resume(with: $0) } }
        try stop()
        let jpeg = picture?.tiffRepresentation.flatMap { NSBitmapImageRep(data: $0) }?.representation(using: .jpeg, properties: [.compressionFactor: 0.8])
        let data = try await Task.detached { try Self.tidied(raw, html: words[0], picture: jpeg) }.value
        guard data.count <= Self.most else { throw Refusal(message: "couldn't save it: the page is over 100 MB") }
        return .page(data, title: words[1])
    }

    /// The page as it stands, without what runs, plays or frames other sites. Each picture is the one that was shown, whatever
    /// screen it's opened on, so it's one that was kept.
    private static let still = """
    (() => {
      const copy = document.documentElement.cloneNode(true);
      const shown = [...document.images];
      [...copy.querySelectorAll('img')].forEach((image, i) => {
        if (shown[i] && shown[i].currentSrc) image.setAttribute('src', shown[i].currentSrc);
        for (const name of ['srcset', 'sizes', 'loading']) image.removeAttribute(name);
      });
      copy.querySelectorAll('script, noscript, iframe, frame, object, embed, video, audio, picture > source, meta[charset], meta[http-equiv], link[rel~=preload], link[rel~=modulepreload], link[rel~=prefetch], link[rel~=preconnect], link[rel~=dns-prefetch]').forEach(e => e.remove());
      const head = copy.querySelector('head');
      if (head) head.insertAdjacentHTML('afterbegin', '<meta charset="utf-8"><meta http-equiv="Content-Security-Policy" content="script-src \\'none\\'">');
      return [(document.doctype ? '<!DOCTYPE html>' : '') + copy.outerHTML, document.title];
    })()
    """

    /// The archive with the page as it stood for its main part, and nothing that runs, plays or was framed.
    nonisolated static func tidied(_ raw: Data, html: String, picture: Data?) throws -> Data {
        guard var archive = try PropertyListSerialization.propertyList(from: raw, format: nil) as? [String: Any],
              var main = archive["WebMainResource"] as? [String: Any] else { throw Refusal(message: "couldn't save it: the page wouldn't be read") }
        main["WebResourceData"] = Data(html.utf8)
        main["WebResourceMIMEType"] = "text/html"
        main["WebResourceTextEncodingName"] = "UTF-8"
        archive["WebMainResource"] = main
        archive["WebSubframeArchives"] = nil
        archive["WebSubresources"] = (archive["WebSubresources"] as? [[String: Any]])?.filter { part in
            let type = (part["WebResourceMIMEType"] as? String ?? "").lowercased()
            return !type.contains("javascript") && !type.hasPrefix("video/") && !type.hasPrefix("audio/")
        }
        archive[pictureKey] = picture
        return try PropertyListSerialization.data(fromPropertyList: archive, format: .binary, options: 0)
    }

    private func stop() throws {
        if let problem { throw problem }
        if !mayGoOn() { throw Refusal(message: "stopped saving: Internet Mode is off") }
    }

    private func wait(_ most: TimeInterval, until done: () -> Bool) async throws {
        let end = ProcessInfo.processInfo.systemUptime + most
        while !done(), ProcessInfo.processInfo.systemUptime < end {
            try stop()
            try await Task.sleep(for: .milliseconds(100))
        }
        try stop()
    }

    // MARK: The site's rules

    private static let session: URLSession = {
        let setup = URLSessionConfiguration.ephemeral
        setup.httpCookieStorage = nil
        setup.urlCredentialStorage = nil
        setup.urlCache = nil
        setup.timeoutIntervalForRequest = 10
        setup.httpAdditionalHeaders = ["User-Agent": WebRequests.userAgent]
        return URLSession(configuration: setup)
    }()

    /// Throws what to say when the page mustn't be fetched.
    func check(_ page: URL) async throws {
        guard PageLink.allows(page), let address = RobotsRules.address(for: page) else { throw Refusal(message: "couldn't save it: it isn't a secure page") }
        if checked[address] == nil {
            guard let (data, response) = try? await Self.session.data(from: address), let status = (response as? HTTPURLResponse)?.statusCode,
                  let rules = RobotsRules(status: status, text: String(decoding: data.prefix(500_000), as: UTF8.self)) else {
                throw Refusal(message: "kept just the link: the site's rules couldn't be read")
            }
            checked[address] = rules
        }
        guard checked[address]?.allows(page) == true else { throw Refusal(message: "kept just the link: the site asks not to be copied") }
    }

    /// A file's own link, by the same rules.
    func download(_ link: URL) async throws -> Found {
        try await check(link)
        let (temporary, response) = try await Self.session.download(from: link)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Refusal(message: "couldn't save it: the site didn't hand it over") }
        // Sent on elsewhere: that site's rules count too.
        if let end = response.url, end != link { try await check(end) }
        try stop()
        return .file(temporary, name: response.suggestedFilename ?? link.lastPathComponent)
    }

    // MARK: On the way there

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard action.targetFrame?.isMainFrame == true, let url = action.request.url else { return action.targetFrame == nil ? .cancel : .allow }
        if reading { return .cancel }  // it's being read: it stays where it is
        do { try await check(url); return .allow } catch {
            problem = error as? Refusal
            return .cancel
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        guard response.isForMainFrame else { return response.canShowMIMEType ? .allow : .cancel }
        if let status = (response.response as? HTTPURLResponse)?.statusCode, status >= 400 {
            problem = Refusal(message: status == 404 ? "couldn't save it: the page isn't there any more" : "couldn't save it: the site said no (\(status))")
            return .cancel
        }
        if ["text/html", "application/xhtml+xml"].contains(response.response.mimeType?.lowercased()) { return .allow }
        file = response.response.url
        return .cancel
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) { arrived = true }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { finished = true }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { finished = true }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if file == nil, problem == nil { problem = Refusal(message: "couldn't save it: \(error.localizedDescription)") }
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { problem = Refusal(message: "couldn't save it: the page stopped working") }
}
