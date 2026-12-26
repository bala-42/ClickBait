import ClickBaitCore
import OSLog
import ScreenCaptureKit
import SwiftUI

/// Monitor: a live view of one window, chosen in macOS's own picker or by a box
/// drawn on the screen, so it only ever sees that window. Frames are drawn and dropped, never saved; capture runs only while the card is open.
@MainActor @Observable
final class MonitorModel: NSObject {
    static let shared = MonitorModel()
    /// A window is chosen, until Stop.
    private(set) var live = false
    private(set) var paused = false
    private(set) var problem: String?
    /// The part of the window shown, in its own widths and heights from its top left; nil: all of it.
    private(set) var part: CGRect?
    @ObservationIgnored let layer = CALayer()
    @ObservationIgnored private var filter: SCContentFilter?
    @ObservationIgnored private var stream: SCStream?
    @ObservationIgnored private var showing = false

    /// The browser tab it was chosen on (user's ask, 2026-12-26: "stay on the exact window/tab"). A browser
    /// draws only the tab in front, and nothing of a covered window; then the tab's own video plays here instead
    /// (user's ask, 2026-12-26: "it must"). Without one, its last picture stays (`waiting`).
    struct Pin {
        /// Whether its tab is the one showing; nil when the browser doesn't answer.
        let inFront: () async -> Bool?
        /// The window's title, cheap to read: a change of tab changes it.
        let title: () -> String?
        /// The tab's video as it is now, while the browser isn't drawing it (`behind`: its tab isn't the one showing).
        var video: (_ behind: Bool) async -> CGImage? = { _ in nil }
        var letGo: () -> Void = {}
    }
    /// The picture is the tab's own video, not the window.
    @ObservationIgnored private(set) var borrowed = false
    private(set) var waiting = false
    @ObservationIgnored private var pin: Pin?
    /// The title its tab was last seen in front with; nil: not known, so ask.
    @ObservationIgnored private var sureTitle: String?
    /// The newest frame, and the last one known to be its tab's.
    @ObservationIgnored private var latest: CVPixelBuffer?
    @ObservationIgnored private var sure: CVPixelBuffer?
    @ObservationIgnored private var asking = false
    @ObservationIgnored private var watch: Task<Void, Never>?

    override init() {
        super.init()
        layer.contentsGravity = .resizeAspect
    }

    func choose(excluding blocked: [String]) {
        problem = nil
        let picker = SCContentSharingPicker.shared
        var configuration = SCContentSharingPickerConfiguration()
        configuration.allowedPickerModes = [.singleWindow]
        configuration.excludedBundleIDs = blocked
        picker.defaultConfiguration = configuration
        picker.add(self)
        picker.isActive = true
        picker.present()
    }

    func show(_ on: Bool) {
        showing = on
        if on { start() } else { halt() }
    }

    func togglePause() {
        paused.toggle()
        if paused { halt() } else { start() }
    }

    func stop(problem: String? = nil) {
        halt()
        show(part: nil)
        (live, paused, filter, self.problem) = (false, false, nil, problem)
        layer.contents = nil
        pinned(to: nil)
        SCContentSharingPicker.shared.isActive = false
    }

    private func picked(_ filter: SCContentFilter, part: CGRect? = nil, pin: Pin? = nil) {
        halt()
        (self.filter, live, paused, problem) = (filter, true, false, nil)
        layer.contents = nil  // the last window's
        pinned(to: pin)
        show(part: part)
        start()
    }

    /// The part of a window under a box drawn on the real screen (`area`, AppKit points): the front window
    /// in the box's middle. What to say when there's none to watch; what was watched before stays then.
    func watch(_ area: CGRect, blocklist: AppBlocklist) async -> String? {
        let box = CGRect(x: area.minX, y: (NSScreen.screens.first?.frame.height ?? 0) - area.maxY, width: area.width, height: area.height)
        guard let (id, frame) = Self.window(at: CGPoint(x: box.midX, y: box.midY)), let part = Self.part(of: frame, under: box) else { return "no window there" }
        guard let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true),
              let window = content.windows.first(where: { $0.windowID == id }) else { return "couldn't show that window" }
        guard !blocklist.isBlocked(bundleID: window.owningApplication?.bundleIdentifier) else { return "that app is on your blocked list" }
        picked(SCContentFilter(desktopIndependentWindow: window), part: part, pin: await Self.pin(window))
        return nil
    }

    /// For a Chrome or Safari window, the tab showing in it now.
    private static func pin(_ window: SCWindow) async -> Pin? {
        guard let app = window.owningApplication, let browser = BrowserTab.browser(for: app.bundleIdentifier) else { return nil }
        let pid = app.processID, middle = Point(x: window.frame.midX, y: window.frame.midY), id = window.windowID
        let tabs: [BrowserTab] = switch browser {
        case .chrome: await Task.detached { ChromeTabs.read(pid: pid, at: middle) }.value
        case .safari: BrowserTab.parse((try? await AppleScriptRunner.run(BrowserTab.safariCaptureScript(at: middle), app: browser.name)) ?? "", browser: browser)
        }
        guard let tab = BrowserTab.pick(tabs, title: window.title) else {
            Log.app.notice("Monitor: \(browser.name, privacy: .public) didn't say which tab")
            return nil
        }
        Log.app.notice("Monitor: on one tab of \(browser.name, privacy: .public)")
        return Pin(inFront: {
            let now: BrowserTab? = switch browser {
            case .chrome: await Task.detached { ChromeTabs.showing(windowID: tab.windowID, pid: pid) }.value
            case .safari: BrowserTab.parse((try? await AppleScriptRunner.run(BrowserTab.safariShowingScript(windowID: tab.windowID), app: browser.name)) ?? "", browser: browser).first
            }
            return now.map(tab.isSame)
        }, title: {
            let list = CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [[String: Any]]
            return list?.first?[kCGWindowName as String] as? String
        }, video: { behind in
            guard let answer = await run(YouTubeControl.watched(behind: behind), in: tab, pid: pid), let data = YouTubeControl.picture(answer),
                  let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
            return CGImageSourceCreateImageAtIndex(source, 0, nil)
        }, letGo: { Task { _ = await run(YouTubeControl.unwatched, in: tab, pid: pid) } })
    }

    private static func run(_ javascript: String, in tab: BrowserTab, pid: pid_t) async -> String? {
        switch tab.browser {
        case .chrome: await Task.detached(priority: .userInitiated) { ChromeTabs.execute(javascript, in: tab, pid: pid) }.value
        case .safari: try? await AppleScriptRunner.run(YouTubeControl.appleScript(javascript, in: tab), app: tab.browser.name)
        }
    }

    func pinned(to pin: Pin?) {
        self.pin?.letGo()
        borrowed = false
        (self.pin, waiting, sureTitle, latest, sure) = (pin, false, nil, nil, nil)
    }

    /// A frame of the window. On a tab, it's shown while the title is the one that tab had when last
    /// asked; otherwise the browser is asked first.
    func take(_ frame: CVPixelBuffer) {
        latest = frame
        guard let pin else { return draw(frame) }
        if !waiting, let sureTitle, sureTitle == pin.title() { draw(frame) } else { Task { await ask() } }
    }

    func ask() async {
        guard let pin, !asking else { return }
        asking = true
        defer { asking = false }
        let title = pin.title(), session = watch
        guard let inFront = await pin.inFront(), session == watch else { return }
        let video = await pin.video(!inFront)
        guard session == watch else { return }
        if let video {
            (borrowed, waiting, sureTitle) = (true, false, nil)
            put(video, part: nil)
        } else if inFront {
            // Just back: the newest frame may still be the other tab's.
            if waiting || borrowed || sure == nil { try? await Task.sleep(for: .milliseconds(250)) }
            guard session == watch, title == pin.title() else { return }
            (waiting, borrowed, sureTitle, sure) = (false, false, title ?? "", latest)
            if let latest { draw(latest) }
        } else {
            // A frame can arrive before the title changes: back to the last one that's surely its own.
            (waiting, borrowed, sureTitle) = (true, false, nil)
            if let sure { draw(sure) }
        }
    }

    private func draw(_ frame: CVPixelBuffer) {
        guard let surface = CVPixelBufferGetIOSurface(frame)?.takeUnretainedValue() else { return }
        put(surface, part: part)
    }

    private func put(_ picture: Any, part: CGRect?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.contents = picture
        layer.contentsRect = Self.rect(of: part)
        CATransaction.commit()
    }

    /// The layer counts from the bottom.
    private static func rect(of part: CGRect?) -> CGRect {
        part.map { CGRect(x: $0.minX, y: 1 - $0.maxY, width: $0.width, height: $0.height) } ?? CGRect(x: 0, y: 0, width: 1, height: 1)
    }

    /// The front window at a point (Quartz) and its frame, not one of Deckhand's.
    private static func window(at point: CGPoint) -> (CGWindowID, CGRect)? {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let under = list.compactMap { info -> (id: CGWindowID, frame: CGRect, pid: pid_t, named: Bool)? in
            guard (info[kCGWindowLayer as String] as? Int) == 0, let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid != getpid(),
                  let id = info[kCGWindowNumber as String] as? CGWindowID, let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds), frame.contains(point) else { return nil }
            return (id, frame, pid, !((info[kCGWindowName as String] as? String) ?? "").isEmpty)
        }
        // Browsers keep invisible helper windows in front: accessibility says whose real one it is, and helpers have no name.
        let app = AXInspector.appWithWindow(at: Point(x: point.x, y: point.y)) ?? under.first?.pid
        let its = under.filter { $0.pid == app }
        return (its.first(where: \.named) ?? its.first).map { ($0.id, $0.frame) }
    }

    /// The box as a part of the window, in the window's own widths and heights; what's outside it is left out.
    static func part(of window: CGRect, under box: CGRect) -> CGRect? {
        let inside = box.intersection(window)
        guard !inside.isNull, inside.width >= 8, inside.height >= 8 else { return nil }
        return CGRect(x: (inside.minX - window.minX) / window.width, y: (inside.minY - window.minY) / window.height,
                      width: inside.width / window.width, height: inside.height / window.height)
    }

    func showWhole() {
        show(part: nil)
        halt()
        start()
    }

    private func show(part: CGRect?) {
        self.part = part
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.contentsRect = Self.rect(of: part)
        CATransaction.commit()
    }

    private func start() {
        guard showing, live, !paused, stream == nil, let filter else { return }
        let configuration = SCStreamConfiguration()
        let size = filter.contentRect.size, part = part ?? CGRect(x: 0, y: 0, width: 1, height: 1)
        // As sharp as the card can show, and no more than the window has.
        let scale = min(CGFloat(filter.pointPixelScale), 1200 / max(size.width * part.width, size.height * part.height, 1), 5000 / max(size.width, size.height, 1))
        configuration.width = max(2, Int(size.width * scale))
        configuration.height = max(2, Int(size.height * scale))
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 10)
        configuration.showsCursor = false
        configuration.queueDepth = 6  // two are kept back for a tab (`latest`, `sure`)
        let stream = SCStream(filter: filter, configuration: configuration, delegate: self)
        self.stream = stream
        if pin != nil {
            sureTitle = nil
            watch = Task { [weak self] in
                // Two tabs can have the same title, and a still page sends no frames.
                while !Task.isCancelled { await self?.ask(); try? await Task.sleep(for: .milliseconds(self?.borrowed == true ? 60 : 1000)) }
            }
        }
        Task {
            do {
                try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: .main)
                try await stream.startCapture()
                // Closed or stopped while it was starting: this one must not keep running.
                if self.stream !== stream { try? await stream.stopCapture() }
            } catch {
                Log.app.error("Monitor didn't start: \(error.localizedDescription, privacy: .public)")
                if self.stream === stream { self.stop(problem: "Couldn't show that window. Choose it again.") }
            }
        }
    }

    private func halt() {
        watch?.cancel()
        watch = nil
        guard let stream else { return }
        self.stream = nil
        Task { try? await stream.stopCapture() }
    }
}

extension MonitorModel: SCContentSharingPickerObserver, SCStreamOutput, SCStreamDelegate {
    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?) {
        nonisolated(unsafe) let filter = filter
        Task { @MainActor in
            // Which window it was, macOS says from 15.2 on.
            if #available(macOS 15.2, *), let window = filter.includedWindows.first { self.picked(filter, pin: await Self.pin(window)) } else { self.picked(filter) }
        }
    }

    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {
        Task { @MainActor in if !self.live { SCContentSharingPicker.shared.isActive = false } }
    }

    nonisolated func contentSharingPickerStartDidFailWithError(_ error: any Error) {
        let words = error.localizedDescription
        Task { @MainActor in self.stop(problem: "macOS couldn't open its window picker: \(words)") }
    }

    nonisolated func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard let buffer = sampleBuffer.imageBuffer else { return }
        nonisolated(unsafe) let frame = buffer
        let id = ObjectIdentifier(stream)
        MainActor.assumeIsolated {  // delivered on the main queue (`addStreamOutput`)
            guard let current = self.stream, ObjectIdentifier(current) == id else { return }
            take(frame)
        }
    }

    nonisolated func stream(_ stream: SCStream, didStopWithError error: any Error) {
        let id = ObjectIdentifier(stream)
        Task { @MainActor in
            guard let current = self.stream, ObjectIdentifier(current) == id else { return }
            self.stop(problem: "The live view ended: the window closed or sharing was stopped.")
        }
    }
}

struct MonitorCard: View {
    let blocked: [String]
    @State private var monitor = MonitorModel.shared

    var body: some View {
        Group {
            if monitor.live {
                VStack(spacing: 8) {
                    MonitorPicture(layer: monitor.layer)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: Look.Corner.tile, style: .continuous))
                        .accessibilityLabel(monitor.part == nil ? "Live view of the window you chose" : "Live view of a part of the window you chose")
                    HStack(spacing: 8) {
                        Circle().fill(monitor.paused || monitor.waiting ? NotchPalette.secondary : .red).frame(width: 8, height: 8)
                        Text(monitor.paused ? "Paused" : monitor.waiting ? "Its tab is behind another" : "Live").font(.system(size: 13, weight: .semibold)).lineLimit(1)
                            .help(monitor.waiting ? "The browser draws only the tab in front. A video keeps playing here if the browser allows JavaScript from Apple Events (Settings); anything else carries on when its tab is back." : "")
                        Spacer()
                        NotchTextButton("Snip a part") { ToolHooks.snipWatch() }
                        if monitor.part != nil, !monitor.paused { NotchTextButton("Whole window") { monitor.showWhole() } }
                        NotchTextButton("Change") { monitor.choose(excluding: blocked) }
                        NotchTextButton(monitor.paused ? "Resume" : "Pause") { monitor.togglePause() }
                        NotchTextButton("Stop") { monitor.stop() }
                    }
                }
                .cardTool()
            } else {
                CardFront(label: "Watch", title: "Keep an eye on one window",
                          words: monitor.problem ?? "It plays here while this card is open. Nothing is saved.") {
                    CardChoice("Whole window", "macwindow", "Choose it, and it plays here") { monitor.choose(excluding: blocked) }
                    CardChoice("Part of a window", "crop", "Drag over it, right on your screen") { ToolHooks.snipWatch() }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { monitor.show(true) }
        .onDisappear { monitor.show(false) }
    }
}

private struct MonitorPicture: NSViewRepresentable {
    let layer: CALayer

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.layer = layer
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}
