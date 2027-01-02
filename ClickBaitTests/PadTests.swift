import AppKit
import ClickBaitCore
import SwiftUI
import Testing
@testable import ClickBait

@MainActor @Suite(.serialized) struct PadTests {
    private func makePads(_ texts: [String] = []) throws -> (PadController, NotchController.Note, UserDefaults, String) {
        let suite = "PadTests-\(UUID())", defaults = try #require(UserDefaults(suiteName: suite))
        if !texts.isEmpty { defaults.set(try JSONEncoder().encode(NotePad(texts)), forKey: "notePad") }
        let pads = PadController(defaults: defaults), shelf = NotchController.Note(text: "", save: { _ in })
        pads.attach(shelf)
        return (pads, shelf, defaults, suite)
    }

    /// Toolbox's Post-its: their own words and titles, folded and opened, and gone once closed (user's ask, 2027-01-02).
    @Test func postItsAreTheirOwnNotes() async throws {
        let notes = PostItNotes()
        defer { for note in notes.notes { notes.close(note) } }
        notes.add()
        let first = try #require(notes.notes.first), panel = try #require(notes.panel(first))
        #expect(first.standIn == "title" && panel.isVisible && panel.isKeyWindow)
        // Ready to type in, without a click.
        let words = try #require(notes.typing)
        words.insertText("Call the plumber\nbefore noon", replacementRange: words.selectedRange())
        for _ in 0..<50 where first.text.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        #expect(first.text == "Call the plumber\nbefore noon")
        let open = panel.frame
        notes.fold(first)
        #expect(panel.frame.height == PostItNotes.strip && panel.frame.maxY == open.maxY && first.standIn == "Call the plumber")
        notes.fold(first)
        #expect(panel.frame == open && first.text == "Call the plumber\nbefore noon")
        notes.add(beside: first)
        let second = try #require(notes.notes.last)
        #expect(notes.notes.count == 2 && second.text.isEmpty && notes.panel(second)?.frame.origin != open.origin)
        notes.close(first)
        #expect(notes.notes.map(\.id) == [second.id] && !panel.isVisible)
        notes.close(second)
        notes.add()
        #expect(notes.notes.count == 1 && notes.notes.first?.text == "")
    }

    @Test func postItsLookLikePostIts() throws {
        let notes = PostItNotes()
        defer { for note in notes.notes { notes.close(note) } }
        for _ in 0..<3 { notes.add() }
        let all = notes.notes
        all[0].text = "Call the plumber\nbefore noon"
        (all[1].title, all[1].text) = ("Shopping", "Rice\nChillies\nA very long line that has to wrap round inside the note")
        (all[2].title, all[2].text) = ("A title that is much too long to fit in the strip", "Words")
        notes.fold(all[2])
        let folder = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-notch")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (index, note) in all.enumerated() {
            let view = try #require(notes.panel(note)?.contentView)
            view.layoutSubtreeIfNeeded()
            try #require(view.sharpRep(scale: 2)).representation(using: .png, properties: [:])?.write(to: folder.appending(path: "post-it-\(index).png"))
        }
    }

    /// The note and the floating ones there were become pages, and stay saved where they were.
    @Test func whatWasThereBecomesPages() throws {
        let suite = "PadTests-\(UUID())", defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("Milk", forKey: "settings.notchNote")
        defaults.set(Data(#"[{"id":"FloatingNote-1","text":"Eggs"},{"id":"FloatingNote-2","text":" "}]"#.utf8), forKey: "floatingNotes")
        let pads = PadController(defaults: defaults), shelf = NotchController.Note(text: "Milk", save: { _ in })
        pads.attach(shelf)
        #expect(pads.pad.pages.map(\.text) == ["Milk", "Eggs"] && shelf.text == "Milk")
        shelf.text = "Milk, bread"
        #expect(PadController(defaults: defaults).pad.text == "Milk, bread" && defaults.data(forKey: "floatingNotes") != nil)
    }

    /// Out: swiped through, typed in, and back in Inventory on the page it was left on.
    @Test(arguments: 1...4) func thePadGoesOutTurnsAndComesBack(round: Int) async throws {
        let (pads, shelf, defaults, suite) = try makePads(["Milk", "Eggs"])
        defer { pads.putBack(); defaults.removePersistentDomain(forName: suite) }
        pads.show()
        let panel = try #require(pads.panel)
        panel.setFrameOrigin(CGPoint(x: -10_000, y: 0))  // away from the user's own swipes
        #expect(pads.out && !panel.canBecomeKey && panel.frame.size == PadController.size)
        panel.wake()
        #expect(panel.canBecomeKey && (panel.firstResponder as? NoteTextBox)?.string == "Milk")
        panel.onSwipe(1)
        try await Task.sleep(for: .milliseconds(700))
        let eggs = try #require(panel.firstResponder as? NoteTextBox)
        #expect(eggs.string == "Eggs")
        #expect(shelf.text == "Eggs")
        eggs.replaceAll(with: "Eggs, six")
        #expect(pads.pad.text == "Eggs, six" && shelf.text == "Eggs, six")
        // Past the last: a new page. ⌘Z there can't bring the other page's words.
        pads.turn(1)
        try await Task.sleep(for: .milliseconds(700))
        let fresh = try #require(panel.firstResponder as? NoteTextBox)
        #expect(fresh.string == "" && fresh !== eggs && fresh.undoManager !== eggs.undoManager && pads.pad.pages.count == 3)
        pads.turn(-1)
        #expect(pads.pad.pages.map(\.text) == ["Milk", "Eggs, six"])
        panel.resignKey()
        #expect(!panel.canBecomeKey)
        pads.putBack()
        #expect(!pads.out && !panel.isVisible && shelf.text == "Eggs, six")
    }

    /// A trackpad's events, sideways: the page turns, and an end of the pad says so (user's report, 2027-01-01). Up and down doesn't turn it.
    @Test func aTrackpadSwipeTurnsThePage() async throws {
        let (pads, _, defaults, suite) = try makePads(["Milk\n" + String(repeating: "more\n", count: 60), "Eggs"]), say = ToolHooks.say
        defer { pads.putBack(); defaults.removePersistentDomain(forName: suite); ToolHooks.say = say }
        var said: [String] = []
        ToolHooks.say = { said.append($0) }
        pads.show()
        let panel = try #require(pads.panel)
        /// 1 began, 2 moving, 4 ended (`kCGScrollWheelEventScrollPhase`).
        func swipe(x: Int32, y: Int32) async throws {
            for (phase, step) in [(1, 1), (2, 2), (2, 10), (2, 20), (2, 20), (2, 20), (4, 0)] as [(Int64, Int32)] {
                let event = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: y * step, wheel2: x * step, wheel3: 0))
                event.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
                event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
                panel.sendEvent(try #require(NSEvent(cgEvent: event)))
            }
            try await Task.sleep(for: .milliseconds(700))
        }
        try await swipe(x: 0, y: -1)
        #expect(pads.pad.at == 0 && said.isEmpty)
        try await swipe(x: 1, y: 0)
        #expect(pads.pad.at == 0 && said == ["this is the first page"])
        try await swipe(x: -1, y: 0)
        #expect(pads.pad.at == 1 && pads.pad.text == "Eggs")
        try await swipe(x: -1, y: 0)
        try await swipe(x: -1, y: 0)
        #expect(pads.pad.at == 2 && said.last == "this page is still empty")
        try await swipe(x: 1, y: 0)
        #expect(pads.pad.text == "Eggs" && pads.pad.pages.count == 2)
    }

    /// Both ways, also right after the other way: the page coming is one width from the one leaving, never over it.
    @Test func pagesSlideSideBySide() async throws {
        let (pads, _, defaults, suite) = try makePads(["Milk", "Eggs"])
        defer { pads.putBack(); defaults.removePersistentDomain(forName: suite) }
        pads.show()
        let panel = try #require(pads.panel), view = try #require(panel.contentView)
        panel.setFrameOrigin(CGPoint(x: -10_000, y: 0))
        func boxes(_ view: NSView) -> [NoteTextBox] { (view as? NoteTextBox).map { [$0] } ?? view.subviews.flatMap(boxes) }
        for (step, coming) in [(1, "Eggs"), (-1, "Milk"), (1, "Eggs")] {
            pads.turn(step)
            var apart: CGFloat?
            for _ in 0..<40 where apart == nil {
                try await Task.sleep(for: .milliseconds(5))
                let both = boxes(view)
                guard both.count == 2, let new = both.first(where: { $0.string == coming }), let old = both.first(where: { $0 !== new }) else { continue }
                apart = new.convert(CGPoint.zero, to: nil).x - old.convert(CGPoint.zero, to: nil).x
            }
            let gap = try #require(apart)
            #expect(abs(gap - CGFloat(step) * PadController.size.width) < 2, "\(coming): \(gap)")
            try await Task.sleep(for: .milliseconds(700))
            #expect(boxes(view).count == 1)
        }
    }

    @Test func everyPadIconHasOneSmallWord() throws {
        for file in ["PadWindow", "NotchViews"] {
            let source = try String(contentsOf: URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "ClickBait/Notch/\(file).swift"), encoding: .utf8)
            for hint in source.matches(of: /hint: "([^"]*)"/) { #expect(hint.1.wholeMatch(of: /[a-z]+|back to the inventory/) != nil, "\(hint.1)") }
        }
    }

    /// Pressed and dragged: by its title, by blank paper, and by any of it while see-through; never by its icons, its words or its corner. A click stays a click.
    @Test(arguments: ["shown", "pulled", "resized", "turned"]) func itsDraggedByItsPaper(how: String) async throws {
        let (pads, _, defaults, suite) = try makePads(["Milk\nBread", "Eggs\nButter"])
        defer { pads.putBack(); defaults.removePersistentDomain(forName: suite) }
        pads.show(at: how == "pulled" ? CGPoint(x: -9_000, y: 500) : nil)
        let panel = try #require(pads.panel)
        panel.setFrameOrigin(CGPoint(x: -10_000, y: 0))
        try await Task.sleep(for: .milliseconds(700))
        if how == "resized" { panel.setFrame(NSPanel.stretched(panel.frame, by: CGSize(width: 157, height: 122), smallest: PadController.smallest, largest: PadController.largest), display: true) }
        if how == "turned" { pads.turn(1) }
        try await Task.sleep(for: .milliseconds(700))
        let size = panel.frame.size
        var moves = 0
        panel.onGrab = { moves += 1 }
        func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) throws -> NSEvent {
            try #require(NSEvent.mouseEvent(with: type, location: CGPoint(x: x, y: size.height - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                            windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
        }
        func press(_ x: CGFloat, _ y: CGFloat, by dragged: CGFloat) throws -> Int {
            moves = 0
            if dragged > 0 { NSApp.postEvent(try mouse(.leftMouseDragged, x + dragged, y), atStart: false) }
            NSApp.postEvent(try mouse(.leftMouseUp, x + dragged, y), atStart: false)
            try panel.sendEvent(mouse(.leftMouseDown, x, y))
            while let left = NSApp.nextEvent(matching: [.leftMouseDragged, .leftMouseUp], until: nil, inMode: .eventTracking, dequeue: true) { panel.sendEvent(left) }
            return moves
        }
        #expect(try !panel.awake && press(40, 50, by: 20) == 1 && panel.awake, "see-through: by its words too")
        for (x, y) in [(CGFloat(30), CGFloat(18)), (30, 4), (110, 34), (200, 300), (30, size.height - 60)] {
            #expect(try press(x, y, by: 20) == 1, "\(x), \(y)")
            #expect(try press(x, y, by: 0) == 0 && press(x, y, by: 2) == 0, "a click at \(x), \(y)")
        }
        #expect(try press(40, 50, by: 20) == 0, "words are selected")
        #expect(try press(size.width - 22, 18, by: 20) == 0 && pads.out, "an icon isn't a handle")
        #expect(try press(size.width - 22, 18, by: 0) == 0 && !pads.out, "a click presses it")
    }

    /// Every icon does its job from one click, see-through or not (user's report, 2027-01-02: "does not work").
    @Test(arguments: [false, true]) func everyIconWorks(awake: Bool) async throws {
        // From the right. "notes" would write a real note and "copy" take the user's clipboard: pressed on an empty page only.
        for (place, name) in ["inventory", "help", "find", "new", "delete", "undo", "notes", "copy", "checkbox", "bullet"].enumerated() {
            let empty = ["notes", "copy", "checkbox", "bullet"].contains(name), say = ToolHooks.say
            var said: [String] = []
            ToolHooks.say = { said.append($0) }
            defer { ToolHooks.say = say }
            let (pads, _, defaults, suite) = try makePads(["Milk", "Eggs", "Gone"])
            defer { pads.putBack(); defaults.removePersistentDomain(forName: suite) }
            pads.turn(1); pads.turn(1); pads.discard()
            if empty { pads.add() }
            pads.show()
            let panel = try #require(pads.panel)
            panel.setFrameOrigin(CGPoint(x: -10_000, y: 0))
            try await Task.sleep(for: .milliseconds(250))
            if awake { panel.wake(); try await Task.sleep(for: .milliseconds(200)) }
            let before = pads.pad, at = CGPoint(x: panel.frame.width - 22 - 26 * CGFloat(place), y: panel.frame.height - 19)
            func mouse(_ type: NSEvent.EventType) throws -> NSEvent {
                try #require(NSEvent.mouseEvent(with: type, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
            }
            NSApp.postEvent(try mouse(.leftMouseUp), atStart: false)
            try panel.sendEvent(mouse(.leftMouseDown))
            while let left = NSApp.nextEvent(matching: [.leftMouseUp], until: nil, inMode: .eventTracking, dequeue: true) { panel.sendEvent(left) }
            try await Task.sleep(for: .milliseconds(150))
            let worked = switch name {
            case "inventory": !pads.out
            case "help": pads.over == .help
            case "find": pads.over == .search
            case "new": pads.pad.pages.count == before.pages.count + 1
            case "delete": pads.pad.pages.count == before.pages.count - 1
            case "undo": pads.pad.text == "Gone"
            case "checkbox": pads.pad.text.hasPrefix("☐")
            case "bullet": pads.pad.text.hasPrefix("•")
            default: true
            }
            #expect(worked, "\(name): \(pads.pad.text)")
            #expect(!["notes", "copy"].contains(name) || said == ["nothing to \(name == "copy" ? "copy" : "send") yet"], "\(name) said nothing")
        }
    }

    /// A click as a hand makes it: through the app's own queue, let go of a moment after the press (user's report, 2027-01-02: none worked).
    @Test(arguments: [false, true], [0.0, 2.0]) func aRealClickPressesAnIcon(awake: Bool, slips: Double) async throws {
        for (place, name) in [(1, "help"), (2, "find"), (3, "new")] {
            let (pads, _, defaults, suite) = try makePads(["Milk"])
            defer { pads.putBack(); defaults.removePersistentDomain(forName: suite) }
            pads.show()
            let panel = try #require(pads.panel)
            panel.setFrame(CGRect(x: -10_000, y: 0, width: 432, height: 511), display: true)  // away from the user's own mouse
            try await Task.sleep(for: .milliseconds(300))
            if awake { panel.wake(); try await Task.sleep(for: .milliseconds(200)) }
            let at = CGPoint(x: panel.frame.width - 22 - 26 * CGFloat(place), y: panel.frame.height - 19), number = panel.windowNumber
            var came: [String] = []
            let watch = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp, .leftMouseDragged]) { if $0.windowNumber == number { came.append("\($0.type.rawValue)") }; return $0 }
            defer { watch.map(NSEvent.removeMonitor) }
            let done = Task.detached {
                for (type, x) in [(NSEvent.EventType.leftMouseDown, 0.0), (.leftMouseDragged, slips), (.leftMouseUp, slips)] where type != .leftMouseDragged || slips > 0 {
                    if let event = NSEvent.mouseEvent(with: type, location: CGPoint(x: at.x + x, y: at.y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: number,
                                                      context: nil, eventNumber: 7, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1) { await NSApp.postEvent(event, atStart: false) }
                    try? await Task.sleep(for: .milliseconds(90))
                }
            }
            await done.value
            try await Task.sleep(for: .milliseconds(300))
            let worked = name == "help" ? pads.over == .help : name == "find" ? pads.over == .search : pads.pad.pages.count == 2
            // Every event passed through the app in turn: nothing held the press back.
            #expect(worked && came.count == (slips > 0 ? 3 : 2), "\(name), awake \(awake), slips \(slips), came \(came)")
        }
    }

    /// Inventory's note can be drawn twice, one on each screen: once the last drawn goes, the icons still have the other's words.
    @Test func itsIconsFindTheNoteThatShows() throws {
        let note = NotchController.Note(text: "Milk", save: { _ in })
        func shown(at x: CGFloat) -> NSWindow {
            let window = NSWindow(contentRect: NSRect(x: x, y: 0, width: 300, height: 200), styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: NoteTextView(note: note) { _ in })
            window.orderFrontRegardless()
            window.contentView?.layoutSubtreeIfNeeded()
            return window
        }
        let here = shown(at: -10_000)
        defer { here.close() }
        autoreleasepool {
            let there = shown(at: -11_000)
            there.contentView = nil
            there.close()
        }
        note.onCaret(NoteEditing.toggleBullet)
        #expect(note.text == "• Milk" && note.textView?.window === here)
    }

    /// macOS gives the pad its clicks, see-through or not: they fell through its clear window to the app behind (user's reports, 2026-12-31).
    @Test func clicksDontFallThroughIt() async throws {
        let (pads, _, defaults, suite) = try makePads(["Milk"])
        defer { pads.putBack(); defaults.removePersistentDomain(forName: suite) }
        pads.show()
        let panel = try #require(pads.panel), screen = try #require(NSScreen.screens.first)
        panel.setFrameOrigin(CGPoint(x: screen.frame.minX + 20, y: screen.frame.minY + 120))
        try await Task.sleep(for: .milliseconds(400))
        for awake in [false, true] {
            if awake { panel.wake() } else { panel.rest() }
            for (x, y) in [(30.0, 18.0), (300, 18), (60, 50), (200, 300), (425, 485)] {
                // Down through whatever else is on this screen just then: the pad has to be among those that would take the click.
                let point = CGPoint(x: panel.frame.minX + x, y: panel.frame.maxY - y)
                var number = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0), over: [Int] = []
                while number > 0, number != panel.windowNumber, over.count < 30 {
                    over.append(number)
                    number = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: number)
                }
                #expect(number == panel.windowNumber, "\(awake) \(x), \(y)")
            }
        }
    }

    @Test func onlyTheNotchIsHome() {
        let screen = [CGRect(x: 0, y: 0, width: 1512, height: 982), CGRect(x: 1512, y: 0, width: 2560, height: 1440)]
        #expect(PadController.isHome(CGPoint(x: 756, y: 980), screens: screen) && PadController.isHome(CGPoint(x: 2792, y: 1439), screens: screen))
        #expect(!PadController.isHome(CGPoint(x: 756, y: 900), screens: screen) && !PadController.isHome(CGPoint(x: 100, y: 980), screens: screen))
    }

    private func press(_ key: String, _ flags: NSEvent.ModifierFlags = .command, code: UInt16 = 0) throws -> NSEvent {
        try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                                      characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: code))
    }

    /// Antinote's ways: lists as they're typed, its keys, answers copied with a click, plain pasting, pages found.
    @Test func itBehavesAsAntinoteDoes() async throws {
        let (pads, _, defaults, suite) = try makePads(["math\nguests : 9\n2 * guests =\ngue", "Shop"])
        defer { pads.putBack(); defaults.removePersistentDomain(forName: suite) }
        pads.show()
        let panel = try #require(pads.panel)
        panel.setFrameOrigin(CGPoint(x: -10_000, y: 0))
        panel.wake()
        let sums = try #require(panel.firstResponder as? NoteTextBox)
        #expect(sums.font?.isFixedPitch == true)
        sums.setSelectedRange(NSRange(location: (sums.string as NSString).length, length: 0))
        #expect(sums.completion == "sts" && sums.delegate?.textView?(sums, doCommandBy: #selector(NSResponder.insertTab(_:))) == true && sums.string.hasSuffix("\nguests"))
        #expect(sums.answerSpots.map(\.words) == ["18"])
        #expect(panel.performKeyEquivalent(with: try press("1")) && pads.pad.text == "Shop")
        try await Task.sleep(for: .milliseconds(700))
        let box = try #require(panel.firstResponder as? NoteTextBox)
        box.setSelectedRange(NSRange(location: 4, length: 0))
        for letter in ["\n", "-", " ", "E", "g", "g"] { box.insertText(letter, replacementRange: box.selectedRange()) }
        #expect(pads.pad.text == "Shop\n• Egg")
        #expect(panel.performKeyEquivalent(with: try press("m", [.command, .shift])) && pads.pad.text == "Shop\n1. Egg")
        #expect(panel.performKeyEquivalent(with: try press("b")) && pads.pad.text == "Shop\n1. **Egg**")
        box.undoManager?.undo()
        #expect(pads.pad.text != "Shop\n1. **Egg**")
        let was = pads.textSize, frame = panel.frame
        #expect(panel.performKeyEquivalent(with: try press("=")) && pads.textSize == was + 1)
        #expect(panel.performKeyEquivalent(with: try press("f")) && pads.over == .search && pads.escaped() && pads.over == nil && !pads.escaped())
        #expect(NSPanel.stretched(frame, by: CGSize(width: 100, height: 50), smallest: PadController.smallest, largest: PadController.largest) == CGRect(x: frame.minX, y: frame.minY - 50, width: frame.width + 100, height: frame.height + 50))
        #expect(NSPanel.stretched(frame, by: CGSize(width: -900, height: -900), smallest: PadController.smallest, largest: PadController.largest).size == PadController.smallest)
        #expect(panel.performKeyEquivalent(with: try press("d")) && pads.pad.pages.count == 1 && pads.pad.bin.count == 1)
        #expect(panel.performKeyEquivalent(with: try press("w")) && !pads.out)
    }

    /// Each of the ? page's examples does what it says.
    @Test func theGuidesExamplesWork() throws {
        for example in PadGuide.examples where !["paste"].contains(example.type) {
            #expect(PadPage.kind(of: example.page) != nil && example.page.hasPrefix(String(example.type.prefix(3))), "\(example.type)")
        }
        let (pads, shelf, defaults, suite) = try makePads(["Milk"])
        defer { defaults.removePersistentDomain(forName: suite) }
        pads.add(PadGuide.examples[0].page)
        #expect(pads.pad.pages.count == 2 && shelf.text.hasPrefix("math: dinner") && PadPage.answers(shelf.text).count == 3)
        pads.turn(-1)
        #expect(shelf.text == "Milk" && pads.pad.pages.count == 2)
    }

    /// `paste` and Return collects what's copied until the page is left.
    @Test func copiesAreCollected() throws {
        let (pads, _, defaults, suite) = try makePads(["Links\npaste"])
        defer { pads.putBack(); defaults.removePersistentDomain(forName: suite) }
        pads.copied("nothing yet")
        pads.show()
        let panel = try #require(pads.panel)
        panel.setFrameOrigin(CGPoint(x: -10_000, y: 0))
        panel.contentView?.layoutSubtreeIfNeeded()
        let box = try #require(pads.note.textView)
        box.setSelectedRange(NSRange(location: 11, length: 0))
        #expect(box.delegate?.textView?(box, doCommandBy: #selector(NSResponder.insertNewline(_:))) == true)
        #expect(pads.collecting && pads.pad.text == "Links\n")
        pads.copied("one"); pads.copied("two")
        #expect(pads.pad.text == "Links\none\ntwo")
        pads.turn(1)
        pads.copied("three")
        #expect(!pads.collecting && pads.pad.pages.first?.text == "Links\none\ntwo")
    }

    /// The strip is its handle, its buttons and the words keep their clicks; and pictures of each kind of page to look at.
    @Test func pagesAsTheyLook() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-notch")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let pages = ["empty": "", "math": "math: dinner\nguests : 6\n18.50 * guests =\nans + 12% =\n10 cm to in\n\ntotal =", "list": "list: shop\n☑ Milk\n☐ Eggs\n☐ Bread",
                     "code": "code: py\ndef hello(name):\n    # say hi\n    return \"hi \" + name * 2\n\nclass Pad(Page):\n    size = 14", "words": "# Trip\nPack the **red** bag, *not* the blue\n1. Socks\n2. Hat\n☑ Tickets\n~~Taxi~~ __Bus__\n// maybe later", "count": "count\nTwo words here\nand a few more",
                     "links": "Watch\nhttps://www.youtube.com/watch?v=dQw4w9WgXcQ&list=PL1234567890\nthen call"]
        for (name, text) in pages {
            let (pads, _, defaults, suite) = try makePads(text.isEmpty ? [] : [text, "Another", "And another"])
            defer { defaults.removePersistentDomain(forName: suite) }
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: PadController.size), styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            let view = NSHostingView(rootView: PadView(pads: pads))
            window.contentView = view
            view.layoutSubtreeIfNeeded()
            if name == "links" {
                let box = try #require(pads.note.textView), layout = try #require(box.layoutManager), container = try #require(box.textContainer)
                layout.ensureLayout(for: container)
                let line = (text as NSString).range(of: "https"), used = layout.lineFragmentUsedRect(forGlyphAt: layout.glyphIndexForCharacter(at: line.location), effectiveRange: nil)
                #expect(used.width < 280 && box.string == text, "shown short, kept whole")
            }
            func handle(_ x: CGFloat, _ fromTop: CGFloat) -> Bool { view.hitTest(NSPoint(x: x, y: PadController.size.height - fromTop)) is PadHandle.HandleView }
            #expect(!handle(200, 90) && handle(PadController.size.width - 8, PadController.size.height - 16))
            if name == "empty" {
                pads.over = .help
                let guide = NSHostingView(rootView: PadView(pads: pads))
                guide.frame = CGRect(x: 0, y: 0, width: 440, height: 1180)
                guide.layoutSubtreeIfNeeded()
                try guide.sharpRep()?.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "pad-guide.png"))
                pads.over = nil
            }
            try view.sharpRep()?.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "pad-\(name).png"))
        }
    }
}
