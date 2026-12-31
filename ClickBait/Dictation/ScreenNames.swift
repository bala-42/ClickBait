import AppKit
import ClickBaitCore

/// The names on the whole screen as dictation starts, for spelling what's said (user's ask, 2026-12-31): one picture of the
/// display being typed on, read by Apple's text recognition on this Mac and dropped at once. Never saved, never sent, not even
/// to the local model: only names come out of it, and those are kept until quitting. Blocked apps aren't in the picture (`ScreenCapturer`).
@MainActor
enum ScreenNames {
    /// Every name read since launch, the latest first: in memory only, gone on quitting (user's ask, 2026-12-31).
    static var kept: [String] = []

    static func read(capturer: ScreenCapturer, blocklist: AppBlocklist, pid: pid_t?) async -> [String] {
        guard CGPreflightScreenCaptureAccess() else { return [] }
        let started = ContinuousClock.now
        let frame = await Task.detached(priority: .userInitiated) { pid.flatMap { AXInspector.focusedWindowFrameOnScreen(pid: $0) } }.value
        let primary = NSScreen.screens.first?.frame.height ?? 0
        let middle = frame.map { NSPoint(x: $0.midX, y: primary - $0.midY) }
        guard let capture = try? await capturer.captureDisplayUnderCursor(excluding: blocklist, at: middle), !Task.isCancelled else { return [] }
        let windows = windowsInFront()
        let boxes = await TextReader.read(capture.image)
        guard !Task.isCancelled else { return [] }
        let display = capture.displayFrame
        let scale = (x: display.width / Double(capture.image.width), y: display.height / Double(capture.image.height))
        let names = Dictation.screenNames(boxes.map { box in
            let point = CGPoint(x: display.minX + box.center.x * scale.x, y: primary - display.maxY + box.center.y * scale.y)
            return (box.text, windows.first { $0.frame.contains(point) }?.app)
        })
        Log.ask.notice("Dictation: \(names.count, privacy: .public) names on screen, read in \(String(describing: ContinuousClock.now - started), privacy: .public)")
        kept = Dictation.keeping(names, over: kept)
        return names
    }

    /// What `task` found, or what was seen before if it takes longer than `limit` (it goes on, for the next time).
    static func within(_ limit: Duration, _ task: Task<[String], Never>?) async -> [String] {
        guard let task else { return kept }
        // Not a task group: that would wait for the slow one anyway.
        let (done, signal) = AsyncStream<Void>.makeStream()
        Task { _ = await task.value; signal.finish() }
        Task { try? await Task.sleep(for: limit); signal.finish() }
        for await _ in done {}
        return kept
    }

    /// The apps' windows, front to back (Quartz).
    private static func windowsInFront() -> [(app: String, frame: CGRect)] {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return windows.compactMap { window in
            guard window[kCGWindowLayer as String] as? Int == 0, let app = window[kCGWindowOwnerName as String] as? String,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
            return (app, frame)
        }
    }
}
