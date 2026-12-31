import AppKit
import Testing
@testable import ClickBait
@testable import ClickBaitCore

/// "Finish my sentence": the grey words and the keys, with nothing typed into the Mac (`insert` is caught).
@MainActor
struct SentenceFinisherTests {
    private func finisher(_ words: String, room: Double = 600) -> (SentenceFinisher, () -> [String]) {
        let finisher = SentenceFinisher()
        final class Typed { var all: [String] = [] }
        let typed = Typed()
        finisher.insert = { typed.all.append($0) }
        finisher.show(words, at: AXInspector.TypingSpot(before: "Could we move the", next: nil, role: "AXTextArea", subrole: nil,
                                                        caret: Rect(x: 200, y: 300, width: 0, height: 17), fieldRight: 200 + room,
                                                        fontName: "Helvetica", fontSize: 14))
        return (finisher, { typed.all })
    }

    @Test func tabTakesAWordAtATime() {
        let (finisher, typed) = finisher(" payment to Friday.")
        #expect(finisher.take(.word) && finisher.take(.word) && finisher.offered == " Friday.")
        #expect(finisher.take(.word) && finisher.offered == nil)
        #expect(typed() == [" payment", " to", " Friday."])
        #expect(!finisher.take(.word))  // nothing offered: ⇥ is the app's
    }

    @Test func theKeyAboveTakesThemAll() {
        let (finisher, typed) = finisher(" payment to Friday.")
        #expect(finisher.take(.all) && typed() == [" payment to Friday."] && finisher.offered == nil)
    }

    @Test func escapeOnlyHidesThem() {
        let (finisher, typed) = finisher(" payment to Friday.")
        #expect(finisher.take(.hide) && finisher.offered == nil && typed().isEmpty && !finisher.take(.hide))
    }

    @Test func typingOnKeepsWhatFits() {
        let (finisher, typed) = finisher(" payment to Friday.")
        for letter in [" ", "p", "a"] { finisher.typed(letter, isShortcut: false) }
        #expect(finisher.offered == "yment to Friday." && typed().isEmpty)
        finisher.typed("x", isShortcut: false)
        #expect(finisher.offered == nil)
    }

    @Test func aShortcutPutsThemAway() {
        let (finisher, _) = finisher(" payment")
        finisher.typed(" ", isShortcut: true)
        #expect(finisher.offered == nil)
    }

    @Test func onlyWhatFitsTheField() {
        let (finisher, _) = finisher(" payment to Friday.", room: 80)
        #expect(finisher.offered == " payment to" || finisher.offered == " payment")
        finisher.hide()
        let (narrow, _) = self.finisher(" payment", room: 5)
        #expect(narrow.offered == nil)
    }

    /// Real text views with the words after them: `finish-sentence.png`, to see they share a line.
    @Test func sitsOnTheLine() throws {
        let canvas = NSImage(size: CGSize(width: 520, height: 210))
        for (row, look) in [("Helvetica", 14.0, false), ("Georgia", 22, true), ("Menlo", 12, false)].enumerated() {
            let window = NSWindow(contentRect: CGRect(x: 100, y: 100, width: 520, height: 60), styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            let text = NSTextView(frame: CGRect(x: 0, y: 0, width: 520, height: 60))
            text.font = NSFont(name: look.0, size: look.1)
            text.string = "Could we move the"
            (text.backgroundColor, text.textColor) = look.2 ? (.black, .white) : (.white, .black)
            window.contentView = text
            text.layoutManager?.ensureLayout(for: try #require(text.textContainer))
            let last = text.firstRect(forCharacterRange: NSRange(location: text.string.count - 1, length: 1), actualRange: nil)
            let primary = try #require(NSScreen.screens.first).frame.height
            let finisher = SentenceFinisher()
            finisher.show(" payment to Friday, g?", at: AXInspector.TypingSpot(
                before: text.string, next: nil, role: "AXTextArea", subrole: nil,
                caret: Rect(x: last.maxX, y: primary - last.maxY, width: 0, height: last.height), fieldRight: window.frame.maxX,
                fontName: look.0, fontSize: look.1))
            let panel = try #require(NSApp.windows.first { $0.isVisible && ($0.contentView as? NSTextField)?.stringValue == finisher.offered })
            #expect(abs(panel.frame.midY - last.midY) < 1)
            canvas.lockFocus()
            let y = CGFloat(140 - row * 70)
            for (view, origin) in [(text as NSView, CGPoint(x: 0, y: y)),
                                   (try #require(panel.contentView), CGPoint(x: panel.frame.minX - 100, y: y + panel.frame.minY - 100))] {
                let rep = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
                view.cacheDisplay(in: view.bounds, to: rep)
                rep.draw(in: CGRect(origin: origin, size: view.bounds.size), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
            }
            canvas.unlockFocus()
            finisher.hide()
        }
        let folder = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-notch")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let tiff = try #require(canvas.tiffRepresentation)
        try NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "finish-sentence.png"))
    }

    /// "Remember how I write": only the user's own words are kept, when they go on to another field; nothing while it's off.
    @Test func whatWasTypedIsKeptOnlyWhenAllowed() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "writing-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "writing.json"), finisher = SentenceFinisher(), quoted = "On Tuesday Priya Raghunathan wrote: hello all. "
        finisher.store = WritingStore(url: file)
        for allowed in [false, true] {
            finisher.remembers = { allowed }
            finisher.typed("Could we", isShortcut: false)
            finisher.follow(quoted + "Could we", pid: 0, app: "Mail")
            finisher.typed(" move the review to Thursday?", isShortcut: false)
            finisher.follow(quoted + "Could we move the review to Thursday?", pid: 0, app: "Mail")
            finisher.follow("", pid: 0, app: "Mail")  // sent
            finisher.follow(quoted, pid: 0, app: "Mail")  // a click into a field with someone else's words
            #expect(finisher.store.memory.texts.map(\.text) == (allowed ? ["Could we move the review to Thursday?"] : []))
        }
        #expect(WritingStore(url: file).memory == finisher.store.memory)
        #expect(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int == 0o600)
        finisher.store.deleteAll()
        #expect(!FileManager.default.fileExists(atPath: file.path) && WritingStore(url: file).memory.texts.isEmpty)
        finisher.hide()
    }
}
