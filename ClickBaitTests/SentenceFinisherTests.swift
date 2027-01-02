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

    /// → on any keyboard; the key above ⇥ only where it isn't Esc.
    @Test func whichKeyTakesWhat() {
        #expect(SentenceFinisher.Key(code: 48, isAboveTab: false) == .word && SentenceFinisher.Key(code: 124, isAboveTab: false) == .all)
        #expect(SentenceFinisher.Key(code: 50, isAboveTab: true) == .all && SentenceFinisher.Key(code: 53, isAboveTab: false) == nil && SentenceFinisher.Key(code: 123, isAboveTab: false) == nil)
    }

    /// Chrome gives a paragraph's box, not the caret's place: one line ends where its box does, wrapped text gets them underneath.
    @Test func aBoxIsEnoughToPlaceThem() throws {
        let text = "Hi Sam, thanks for sending the report. I will"
        for (name, size) in [("Arial", 13.0), ("Helvetica", 16), ("Georgia", 18), ("Menlo", 13), ("Times New Roman", 16)] {
            let font = try #require(NSFont(name: name, size: size))
            let line = (text as NSString).size(withAttributes: [.font: font])
            let one = try #require(AXInspector.place(after: text, in: Rect(x: 50, y: 80, width: line.width, height: line.height)))
            #expect(!one.isUnder && one.caret == Rect(x: 50 + line.width, y: 80, width: 0, height: line.height))
            for room in [line.width * 0.95, line.width * 0.6, line.width * 0.3] {
                let box = (text as NSString).boundingRect(with: CGSize(width: room, height: 900), options: .usesLineFragmentOrigin, attributes: [.font: font])
                let wrapped = try #require(AXInspector.place(after: text, in: Rect(x: 50, y: 80, width: box.width, height: box.height)))
                #expect(wrapped.isUnder && wrapped.caret.x == 50 && wrapped.caret.y > 80 + box.height, "\(name) \(room)")
            }
        }
        #expect(AXInspector.place(after: text, in: Rect(x: 0, y: 0, width: 0, height: 0)) == nil)
    }

    /// Under a paragraph they stay where they are as words are taken.
    @Test func underAParagraphTheyStayPut() throws {
        let finisher = SentenceFinisher()
        finisher.insert = { _ in }
        finisher.show(" payment to Friday.", at: AXInspector.TypingSpot(before: "Could we move the", next: nil, role: "AXTextArea", subrole: nil,
            caret: Rect(x: 200, y: 300, width: 0, height: 18), fieldRight: 800, fontName: "Arial", fontSize: 13, isUnder: true))
        func left() -> CGFloat? { NSApp.windows.first { $0.isVisible && ($0.contentView as? NSTextField)?.stringValue == finisher.offered }?.frame.minX }
        let first = try #require(left())
        #expect(finisher.take(.word) && left() == first)
        finisher.hide()
    }

    /// The window is read once the typing stops, and a key stops the reading (user's report, 2027-01-02: WhatsApp typed slowly).
    @Test func theWindowIsReadOnlyWhenTypingStops() async throws {
        final class Reads: @unchecked Sendable {
            private let lock = NSLock()
            private var all = (begun: 0, stopped: 0)
            var seen: (begun: Int, stopped: Int) { lock.withLock { all } }
            func begin() -> Int { lock.withLock { all.begun += 1; return all.begun } }
            func stop() { lock.withLock { all.stopped += 1 } }
        }
        let finisher = SentenceFinisher(), reads = Reads()
        finisher.reads = { _ in
            // The first goes on until it's stopped.
            guard reads.begin() == 1 else { return "Priya: lunch at one?" }
            for _ in 0..<1000 {
                if Task.isCancelled { reads.stop(); return nil }
                Thread.sleep(forTimeInterval: 0.01)
            }
            return nil
        }
        func until(_ done: () -> Bool) async throws {
            for _ in 0..<80 where !done() { try await Task.sleep(for: .milliseconds(100)) }
        }
        for text in ["H", "Hi", "Hi P", "Hi Pr"] {
            finisher.typed("x", isShortcut: false)
            finisher.follow(text, pid: 1, app: "WhatsApp")
            try await Task.sleep(for: .milliseconds(450))
        }
        #expect(reads.seen.begun == 0, "read while typing")
        try await until { reads.seen.begun == 1 }
        #expect(reads.seen.begun == 1)
        finisher.typed("i", isShortcut: false)
        try await until { reads.seen.stopped == 1 }
        #expect(reads.seen.stopped == 1, "a key didn't stop it")
        // Stopped half way, it's read again at the next rest, and then not again.
        finisher.follow("Hi Pri", pid: 1, app: "WhatsApp")
        try await until { reads.seen.begun == 2 }
        try await Task.sleep(for: .milliseconds(500))
        finisher.follow("Hi Priy", pid: 1, app: "WhatsApp")
        try await Task.sleep(for: .milliseconds(1800))
        #expect(reads.seen.begun == 2 && reads.seen.stopped == 1)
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
