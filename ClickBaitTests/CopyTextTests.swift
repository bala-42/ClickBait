import AppKit
import CoreImage
import Testing
@testable import ClickBait

/// Copy text's reading: a QR code's contents first, else the text, on real pictures.
struct CopyTextTests {
    private func picture(_ draw: (CGContext) -> Void) throws -> CGImage {
        let context = try #require(CGContext(data: nil, width: 600, height: 200, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(.white)
        context.fill(CGRect(x: 0, y: 0, width: 600, height: 200))
        draw(context)
        return try #require(context.makeImage())
    }

    @Test func readsText() async throws {
        let image = try picture { context in
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            ("Invoice 2041 paid" as NSString).draw(at: CGPoint(x: 30, y: 80), withAttributes: [.font: NSFont.systemFont(ofSize: 40), .foregroundColor: NSColor.black])
        }
        let found = try #require(await ScreenArea.copyableText(in: image))
        #expect(!found.isCode && found.text.contains("Invoice 2041"))
    }

    @Test func readsAQRCode() async throws {
        let filter = try #require(CIFilter(name: "CIQRCodeGenerator"))
        filter.setValue(Data("https://clickbait.example/qr".utf8), forKey: "inputMessage")
        let code = try #require(filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 6, y: 6)))
        let image = try #require(CIContext().createCGImage(code, from: code.extent))
        let found = try #require(await ScreenArea.copyableText(in: image))
        #expect(found.isCode && found.text == "https://clickbait.example/qr")
    }

    @Test func onlyWebLinksInACodeCanBeOpened() {
        #expect(ScreenArea.link(in: "https://clickbait.example/qr")?.site == "clickbait.example")
        #expect(ScreenArea.link(in: "https://apple.com@evil.example/pay")?.site == "evil.example")  // names where it really goes
        for other in ["WIFI:S:Home;T:WPA;P:secret;;", "file:///etc/passwd", "tel:123", "hello", "https://"] { #expect(ScreenArea.link(in: other) == nil, "\(other)") }
    }

    @MainActor @Test func theDragHintShowsUntilTheMouseIsPressed() throws {
        let before = WatchAreaPicker.dragHint
        defer { WatchAreaPicker.dragHint = before }
        var hints: [String?] = [], area: CGRect? = .zero
        WatchAreaPicker.dragHint = { hints.append($0) }
        let others = Set(NSApp.windows.map(ObjectIdentifier.init))
        WatchAreaPicker.pick { area = $0 }
        defer { WatchAreaPicker.finish(nil) }
        #expect(hints == ["click and drag"])
        let panel = try #require(NSApp.windows.first { !others.contains(ObjectIdentifier($0)) })
        #expect(panel.level < .screenSaver)  // the companion's: its pill is over the dimming
        let press = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: CGPoint(x: 50, y: 50), modifierFlags: [], timestamp: 0,
                                                    windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        panel.contentView?.mouseDown(with: press)
        #expect(hints == ["click and drag", nil])
        WatchAreaPicker.finish(nil)
        #expect(area == nil && hints.last == .some(nil))
    }

    /// A screenshot's size while its box is dragged, in the picture's own pixels, and no bigger than the screen.
    @MainActor @Test func aScreenshotSaysHowBigItWillBe() throws {
        let before = WatchAreaPicker.dragHint
        defer { WatchAreaPicker.dragHint = before }
        var hints: [String?] = [], area: CGRect?
        WatchAreaPicker.dragHint = { hints.append($0) }
        let others = Set(NSApp.windows.map(ObjectIdentifier.init))
        WatchAreaPicker.pick(showsSize: true) { area = $0 }
        defer { WatchAreaPicker.finish(nil) }
        let panel = try #require(NSApp.windows.first { !others.contains(ObjectIdentifier($0)) && $0.contentView?.frame.width ?? 0 > 400 }), view = try #require(panel.contentView)
        func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) throws -> NSEvent {
            try #require(NSEvent.mouseEvent(with: type, location: CGPoint(x: x, y: y), modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        }
        let scale = Int(panel.backingScaleFactor)
        view.mouseDown(with: try mouse(.leftMouseDown, 300, 300))
        view.mouseDragged(with: try mouse(.leftMouseDragged, 180, 250))
        #expect(hints.last == "\(120 * scale) × \(50 * scale)")
        view.mouseDragged(with: try mouse(.leftMouseDragged, -90, 200))  // off the screen's left edge
        #expect(hints.last == "\(300 * scale) × \(100 * scale)")
        view.mouseUp(with: try mouse(.leftMouseUp, -90, 200))
        #expect(hints.last == .some(nil))
        let taken = try #require(area)
        #expect(taken.size == CGSize(width: 300, height: 100))
        #expect(ScreenArea.pixels(of: taken, in: panel.frame, scale: panel.backingScaleFactor).size == CGSize(width: 300 * scale, height: 100 * scale))
    }
}
