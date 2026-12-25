import ClickBaitCore
import OSLog
import ScreenCaptureKit
import SwiftUI

/// Monitor: a live view of one window, chosen in macOS's own picker or by a box
/// drawn on the screen, so it only ever sees that window. Frames are drawn and dropped, never saved; capture runs only while the card is open.
@MainActor @Observable
final class MonitorModel: NSObject {
    static let shared = MonitorModel()
    /// A window is chosen: the card sits beside Home until Stop.
    private(set) var live = false
    private(set) var paused = false
    private(set) var problem: String?
    /// The part of the window shown, in its own widths and heights from its top left; nil: all of it.
    private(set) var part: CGRect?
    @ObservationIgnored let layer = CALayer()
    @ObservationIgnored private var filter: SCContentFilter?
    @ObservationIgnored private var stream: SCStream?
    @ObservationIgnored private var showing = false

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
        SCContentSharingPicker.shared.isActive = false
    }

    private func picked(_ filter: SCContentFilter, part: CGRect? = nil) {
        halt()
        (self.filter, live, paused, problem) = (filter, true, false, nil)
        layer.contents = nil  // the last window's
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
        picked(SCContentFilter(desktopIndependentWindow: window), part: part)
        return nil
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
        // The layer counts from the bottom.
        layer.contentsRect = part.map { CGRect(x: $0.minX, y: 1 - $0.maxY, width: $0.width, height: $0.height) } ?? CGRect(x: 0, y: 0, width: 1, height: 1)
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
        let stream = SCStream(filter: filter, configuration: configuration, delegate: self)
        self.stream = stream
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
        guard let stream else { return }
        self.stream = nil
        Task { try? await stream.stopCapture() }
    }
}

extension MonitorModel: SCContentSharingPickerObserver, SCStreamOutput, SCStreamDelegate {
    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?) {
        nonisolated(unsafe) let filter = filter
        Task { @MainActor in self.picked(filter) }
    }

    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {
        Task { @MainActor in if !self.live { SCContentSharingPicker.shared.isActive = false } }
    }

    nonisolated func contentSharingPickerStartDidFailWithError(_ error: any Error) {
        let words = error.localizedDescription
        Task { @MainActor in self.stop(problem: "macOS couldn't open its window picker: \(words)") }
    }

    nonisolated func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard let surface = sampleBuffer.imageBuffer.flatMap({ CVPixelBufferGetIOSurface($0)?.takeUnretainedValue() }) else { return }
        nonisolated(unsafe) let frame = surface
        let id = ObjectIdentifier(stream)
        MainActor.assumeIsolated {  // delivered on the main queue (`addStreamOutput`)
            guard let current = self.stream, ObjectIdentifier(current) == id else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.contents = frame
            CATransaction.commit()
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
                        Circle().fill(monitor.paused ? NotchPalette.secondary : .red).frame(width: 8, height: 8)
                        Text(monitor.paused ? "Paused" : "Live").font(.system(size: 13, weight: .semibold))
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
