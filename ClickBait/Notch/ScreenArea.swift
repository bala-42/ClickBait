import AppKit
import ClickBaitCore
import OSLog
import SwiftUI
import Vision

/// Reading part of the screen (Capture's Copy text): the area's picture, and its text or QR
/// code, read on this Mac.
enum ScreenArea {
    /// That part of the screen (global points), at full resolution; ClickBait's own windows left out.
    static func picture(of area: CGRect, blocklist: AppBlocklist, with capturer: ScreenCapturer = ScreenCapturer()) async -> CGImage? {
        guard let capture = try? await capturer.captureDisplayUnderCursor(excluding: blocklist, at: NSPoint(x: area.midX, y: area.midY)) else { return nil }
        let scale = capture.backingScale
        let crop = CGRect(x: (area.minX - capture.displayFrame.minX) * scale,
                          y: (capture.displayFrame.maxY - area.maxY) * scale,
                          width: area.width * scale, height: area.height * scale).integral
        return capture.image.cropping(to: crop)
    }

    /// Copy text (user's ask, 2026-11-02, after Vorssaint's): a QR code's contents, else the
    /// area's text, line by line; nil when there's nothing to read.
    static func copyableText(in image: CGImage) async -> (text: String, isCode: Bool)? {
        if let code = code(in: image) { return (code, true) }
        let text = await TextReader.read(image).map(\.text).joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : (text, false)
    }

    /// What the QR code there says.
    static func code(in image: CGImage) -> String? {
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        try? VNImageRequestHandler(cgImage: image).perform([request])
        return request.results?.lazy.compactMap(\.payloadStringValue).first { !$0.isEmpty }
    }

    /// The web page a code points to, and the site to name before opening it: anything else is only copied.
    static func link(in code: String) -> (url: URL, site: String)? {
        guard let url = URL(string: code.trimmingCharacters(in: .whitespacesAndNewlines)), let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme), let site = url.host(percentEncoded: true), !site.isEmpty else { return nil }
        return (url, site)
    }
}

/// Drag a box around what to watch (Esc cancels): a dimmed screen with the box clear.
@MainActor
enum WatchAreaPicker {
    private static var panels: [NSPanel] = []
    private static var done: ((CGRect?) -> Void)?
    /// "click and drag" by the pointer (user's ask, 2026-12-26): true while a box is waited for, false once
    /// the mouse is pressed or it's over (set by the app delegate).
    static var dragHint: (Bool) -> Void = { _ in }

    /// `hint`: what to do, near the top of each screen until the drag starts.
    static func pick(hint: String? = nil, _ completion: @escaping (CGRect?) -> Void) {
        finish(nil)
        done = completion
        panels = NSScreen.screens.map { screen in
            let panel = PickerPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue - 1)  // the companion and its pill over the dimming
            panel.ignoresMouseEvents = false
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel.contentView = PickerView(frame: CGRect(origin: .zero, size: screen.frame.size), screenOrigin: screen.frame.origin, hint: hint)
            panel.orderFrontRegardless()
            panel.makeKey()
            return panel
        }
        NSCursor.crosshair.push()
        dragHint(true)
    }

    static func finish(_ area: CGRect?) {
        guard !panels.isEmpty || done != nil else { return }
        if !panels.isEmpty { NSCursor.pop() }
        panels.forEach { $0.orderOut(nil) }
        panels = []
        dragHint(false)
        let completion = done
        done = nil
        completion?(area)
    }

    private final class PickerPanel: NSPanel {
        override var canBecomeKey: Bool { true }
    }

    private final class PickerView: NSView {
        let screenOrigin: CGPoint
        let hint: String?
        private var start: CGPoint?
        private var current: CGPoint?

        init(frame: CGRect, screenOrigin: CGPoint, hint: String?) {
            (self.screenOrigin, self.hint) = (screenOrigin, hint)
            super.init(frame: frame)
        }
        required init?(coder: NSCoder) { nil }

        override var acceptsFirstResponder: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func keyDown(with event: NSEvent) { if event.keyCode == 53 { WatchAreaPicker.finish(nil) } }
        override func mouseDown(with event: NSEvent) { WatchAreaPicker.dragHint(false); start = convert(event.locationInWindow, from: nil); current = start; needsDisplay = true }
        override func mouseDragged(with event: NSEvent) { current = convert(event.locationInWindow, from: nil); needsDisplay = true }
        override func mouseUp(with event: NSEvent) {
            guard let box = box, box.width > 12, box.height > 8 else { WatchAreaPicker.finish(nil); return }
            WatchAreaPicker.finish(box.offsetBy(dx: screenOrigin.x, dy: screenOrigin.y))
        }

        private var box: CGRect? {
            guard let start, let current else { return nil }
            return CGRect(x: min(start.x, current.x), y: min(start.y, current.y), width: abs(current.x - start.x), height: abs(current.y - start.y))
        }

        override func draw(_ dirtyRect: NSRect) {
            NSColor.black.withAlphaComponent(0.35).setFill()
            bounds.fill()
            if box == nil, let hint {
                let words = NSAttributedString(string: hint, attributes: [.font: NSFont.systemFont(ofSize: 17, weight: .semibold), .foregroundColor: NSColor.white])
                let size = words.size(), pill = CGRect(x: bounds.midX - size.width / 2 - 20, y: bounds.maxY - 140, width: size.width + 40, height: size.height + 20)
                NSColor.black.withAlphaComponent(0.8).setFill()
                NSBezierPath(roundedRect: pill, xRadius: pill.height / 2, yRadius: pill.height / 2).fill()
                words.draw(at: CGPoint(x: pill.minX + 20, y: pill.minY + 10))
            }
            guard let box else { return }
            NSColor.clear.setFill()
            box.fill(using: .copy)
            NSColor.white.setStroke()
            let path = NSBezierPath(rect: box.insetBy(dx: 0.5, dy: 0.5))
            path.lineWidth = 1.5
            path.stroke()
        }
    }
}
