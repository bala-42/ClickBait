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
        var hints: [Bool] = [], area: CGRect? = .zero
        WatchAreaPicker.dragHint = { hints.append($0) }
        let others = Set(NSApp.windows.map(ObjectIdentifier.init))
        WatchAreaPicker.pick { area = $0 }
        defer { WatchAreaPicker.finish(nil) }
        #expect(hints == [true])
        let panel = try #require(NSApp.windows.first { !others.contains(ObjectIdentifier($0)) })
        #expect(panel.level < .screenSaver)  // the companion's: its pill is over the dimming
        let press = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: CGPoint(x: 50, y: 50), modifierFlags: [], timestamp: 0,
                                                    windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        panel.contentView?.mouseDown(with: press)
        #expect(hints == [true, false])
        WatchAreaPicker.finish(nil)
        #expect(area == nil && hints.last == false)
    }
}
