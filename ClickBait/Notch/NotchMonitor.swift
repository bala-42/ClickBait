import ClickBaitCore
import OSLog
import ScreenCaptureKit
import SwiftUI

/// Monitor: a live view of one window, chosen in macOS's own picker, so it only ever sees that
/// window. Frames are drawn and dropped, never saved; capture runs only while the card is open.
@MainActor @Observable
final class MonitorModel: NSObject {
    static let shared = MonitorModel()
    /// A window is chosen: the card sits beside Home until Stop.
    private(set) var live = false
    private(set) var paused = false
    private(set) var problem: String?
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
        (live, paused, filter, self.problem) = (false, false, nil, problem)
        layer.contents = nil
        SCContentSharingPicker.shared.isActive = false
    }

    private func picked(_ filter: SCContentFilter) {
        halt()
        (self.filter, live, paused, problem) = (filter, true, false, nil)
        start()
    }

    private func start() {
        guard showing, live, !paused, stream == nil, let filter else { return }
        let configuration = SCStreamConfiguration()
        let size = filter.contentRect.size, scale = min(1, 1200 / max(size.width, size.height, 1))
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
                        .accessibilityLabel("Live view of the window you chose")
                    HStack(spacing: 8) {
                        Circle().fill(monitor.paused ? NotchPalette.secondary : .red).frame(width: 7, height: 7)
                        Text(monitor.paused ? "Paused" : "Live").font(.system(size: 11, weight: .semibold))
                        Spacer()
                        NotchTextButton("Change window") { monitor.choose(excluding: blocked) }
                        NotchTextButton(monitor.paused ? "Resume" : "Pause") { monitor.togglePause() }
                        NotchTextButton("Stop") { monitor.stop() }
                    }
                }
                .padding(12)
            } else {
                VStack(spacing: 10) {
                    Text("Keep an eye on one window").font(.system(size: 14, weight: .semibold))
                    Text(monitor.problem ?? "It plays here while this card is open. Nothing is saved.")
                        .font(.system(size: 11)).foregroundStyle(NotchPalette.secondary)
                    NotchTextButton("Choose a window") { monitor.choose(excluding: blocked) }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .notchCard()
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

/// TempBox's place in the deck. shortcut: off, with no network code, until an email provider is chosen.
struct TempBoxCard: View {
    var body: some View {
        VStack(spacing: 8) {
            Text("TempBox is off").font(.system(size: 14, weight: .semibold))
            Text("Throwaway email addresses for sign-ups. It isn't built yet: it needs an email provider first.")
                .font(.system(size: 11)).foregroundStyle(NotchPalette.secondary)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 98)
        .notchCard()
    }
}
