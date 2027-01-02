import AppKit
import ClickBaitCore
import SwiftUI

/// Inventory's note taken out: a larger pad over everything, full-screen apps too, whose pages turn with a sideways swipe
/// (user's ask, 2026-12-31, after Antinote; before, Toolbox's floating notes, 2026-12-25). In Inventory it's one note, the
/// page on top, and a swipe there goes on to the next card (user's ask, 2026-12-31).
@MainActor @Observable
final class PadController {
    static let shared = PadController()

    private(set) var pad: NotePad { didSet { if pad != oldValue { save() } } }
    private(set) var out = false
    /// Which way the last page went.
    private(set) var forward = true
    /// What's copied goes on this page (`paste` and Return).
    private(set) var collecting = false
    /// What goes between two copies.
    @ObservationIgnored private var between = "\n"
    /// Over the page: how it works, or a search through them all.
    enum Over { case help, search }
    var over: Over?
    /// ⌘+ and ⌘−.
    private(set) var textSize: CGFloat
    static let textSizes: ClosedRange<CGFloat> = 11...24
    @ObservationIgnored private(set) var panel: NotePanel?
    /// Folds the notch when the pad leaves it (set by the app delegate).
    @ObservationIgnored var onOut: () -> Void = {}
    /// The page being shown out here; Inventory's own is `shelf`.
    @ObservationIgnored private var notes: [UUID: NotchController.Note] = [:]
    @ObservationIgnored private weak var shelf: NotchController.Note?
    @ObservationIgnored private let defaults: UserDefaults
    private static let key = "notePad", window = "NotePad", sizeKey = "notePadTextSize"
    static let size = CGSize(width: 440, height: 500)

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        textSize = min(max(defaults.object(forKey: Self.sizeKey) as? Double ?? 14, Self.textSizes.lowerBound), Self.textSizes.upperBound)
        if let saved = defaults.data(forKey: Self.key), let pad = try? JSONDecoder().decode(NotePad.self, from: saved) {
            self.pad = pad
        } else {
            // The note there was, and the floating ones its + added; both stay saved where they were.
            struct Extra: Decodable { let text: String }
            let extras = defaults.data(forKey: "floatingNotes").flatMap { try? JSONDecoder().decode([Extra].self, from: $0) } ?? []
            pad = NotePad([defaults.string(forKey: AppSettings.noteKey) ?? ""] + extras.map(\.text))
        }
    }

    private func save() { defaults.set(try? JSONEncoder().encode(pad), forKey: Self.key) }

    /// Every page's words, for searches.
    var words: String { pad.pages.map(\.text).joined(separator: "\n\n") }

    /// Inventory's note is the page on top.
    func attach(_ note: NotchController.Note) {
        shelf = note
        note.text = pad.text
        note.onEdit = { [weak self] text in
            guard let self, pad.text != text else { return }
            pad.text = text
            notes[pad.page.id]?.text = text
        }
        note.onReturn = { [weak self] in self?.entered($0, first: $1, by: $2) ?? false }
    }

    /// The page on top, out here.
    var note: NotchController.Note { note(of: pad.page) }

    func note(of page: NotePad.Page) -> NotchController.Note {
        if let note = notes[page.id] { return note }
        let id = page.id
        let note = NotchController.Note(text: page.text) { [weak self] text in
            guard let self, pad.page.id == id, pad.text != text else { return }
            pad.text = text
            shelf?.text = text
        }
        note.onReturn = { [weak self] in self?.entered($0, first: $1, by: $2) ?? false }
        notes[id] = note
        return note
    }

    /// The one being typed in out here: dictation goes into it.
    var typing: NoteTextBox? { out && note.isTyping ? note.textView : nil }

    // MARK: Pages

    func turn(_ step: Int) {
        let page = pad.page.id
        change(forward: step > 0) { $0.turn(step) }
        // Nothing past an empty last page, nor before the first: said, or it looks broken (user's report, 2027-01-01).
        if pad.page.id == page { ToolHooks.say(step > 0 ? "this page is still empty" : "this is the first page") }
    }
    /// A new page, with `text` on it (the ? page's examples).
    func add(_ text: String = "") {
        let page = pad.page.id
        change(forward: true) { $0.add(); return true }
        if text.isEmpty, pad.page.id == page { ToolHooks.say("this page is still empty") }
        guard !text.isEmpty else { return }
        note.text = text
        if let box = note.textView { box.string = text; box.readPage() }
    }
    func discard() {
        if pad.pages.count == 1, pad.page.isBlank { return ToolHooks.say("nothing to throw away") }
        change(forward: false) { $0.discard(); return true }
    }
    func open(_ id: UUID) { change(forward: (pad.pages.firstIndex { $0.id == id } ?? 0) > pad.at) { $0.open(id); return true } }

    /// The pad's own keys, Antinote's (user's ask, 2026-12-31).
    func pressed(_ event: NSEvent) -> Bool {
        let keys = event.modifierFlags.intersection([.command, .shift, .option, .control])
        guard keys == .command || keys == [.command, .shift] else { return false }
        switch (event.charactersIgnoringModifiers?.lowercased() ?? "", keys == .command) {
        case ("[", true): turn(-1)
        case ("]", true): turn(1)
        case ("n", true): add()
        case ("d", true): discard()
        case ("w", true): putBack()
        case ("f", true): show(over == .search ? nil : .search)
        case ("=", true), ("+", _): resize(by: 1)
        case ("-", true): resize(by: -1)
        case ("1", true): pad.pages.last.map { open($0.id) }
        case _ where event.keyCode == 18 && keys != .command: pad.promote()
        default: return false
        }
        return true
    }

    /// Esc: closes what's over the page, or stops collecting. False: nothing to close.
    func escaped() -> Bool {
        if over != nil { show(nil) } else if collecting { collecting = false } else { return false }
        return true
    }

    func show(_ over: Over?) {
        withAnimation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : Look.Motion.reveal) { self.over = over }
    }

    private func resize(by step: CGFloat) {
        textSize = min(max(textSize + step, Self.textSizes.lowerBound), Self.textSizes.upperBound)
        defaults.set(Double(textSize), forKey: Self.sizeKey)
    }
    func bringBack() { change(forward: true) { $0.bringBack(); return true } }

    private func change(forward: Bool, _ edit: (inout NotePad) -> Bool) {
        var next = pad
        guard edit(&next), next.page.id != pad.page.id else { return }
        let before = pad.page.id
        collecting = false
        over = nil
        self.forward = forward
        SoundCues.play(forward ? .turn : .turnBack)
        withAnimation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : Look.Motion.reveal) { pad = next }
        shelf?.text = pad.text
        // The page leaving keeps its words until it's gone.
        notes = notes.filter { [before, next.page.id].contains($0.key) }
    }

    // MARK: Out and back

    func toggle() { out ? putBack() : show() }

    /// Where it was left, or with its strip under `grabbed` (screen).
    func show(at grabbed: CGPoint? = nil) {
        let panel = panel ?? makePanel()
        self.panel = panel
        notes = [:]
        out = true
        let view = PadHostingView(rootView: PadView(pads: self, grows: grabbed != nil))
        view.sizingOptions = []  // as large as it's dragged to be
        panel.contentView = view
        if let grabbed {
            panel.setFrameOrigin(CGPoint(x: grabbed.x - Self.grip.x, y: grabbed.y - panel.frame.height + Self.grip.y))
        } else if !NSScreen.screens.contains(where: { $0.visibleFrame.intersects(panel.frame) }), let room = NSScreen.main?.visibleFrame {
            panel.setFrameOrigin(CGPoint(x: room.maxX - panel.frame.width - 24, y: room.maxY - panel.frame.height - 24))
        }
        panel.rest()
        panel.orderFrontRegardless()
        SoundCues.play(.takeOut)
    }

    func putBack() {
        guard out else { return }
        collecting = false
        over = nil
        out = false
        panel?.orderOut(nil)
        panel?.contentView = nil  // its text view lets go of the note
        panel?.alphaValue = 1
        notes = [:]
        shelf?.text = pad.text
        SoundCues.play(.gather)
    }

    /// Where a pad being pulled out is held.
    private static let grip = CGPoint(x: 90, y: 16)

    /// Pulled out of Inventory by its heading: the pad under the pointer until it's let go.
    func open() {
        show()
        onOut()
    }
    func pull() {
        guard !out else { return }
        show(at: NSEvent.mouseLocation)
        onOut()
        follow(leaving: true)
        if out { panel?.wake() }
    }

    /// Moves with the pointer until it's let go; over the notch it goes back into Inventory. Tracked here, not by the view that
    /// was pressed: the notch folds under it.
    func follow(leaving: Bool = false) {
        guard let panel else { return }
        let start = NSEvent.mouseLocation, origin = panel.frame.origin
        var left = !leaving, over = false
        while let event = NSApp.nextEvent(matching: [.leftMouseDragged, .leftMouseUp], until: .distantFuture, inMode: .eventTracking, dequeue: true) {
            let pointer = NSEvent.mouseLocation
            panel.setFrameOrigin(CGPoint(x: origin.x + pointer.x - start.x, y: origin.y + pointer.y - start.y))
            let inside = Self.isHome(pointer)
            if !inside { left = true }
            if (left && inside) != over {
                over = left && inside
                panel.alphaValue = over ? 0.5 : 1
                TakeMeThere.say?(over ? "let go to put it back" : nil)
            }
            if event.type == .leftMouseUp { break }
        }
        guard over else { return }
        TakeMeThere.say?(nil)
        putBack()
    }

    /// Its corner dragged: larger or smaller, its top left staying where it is (user's ask, 2026-12-31). Kept for the next time.
    func stretch() {
        guard let panel else { return }
        let start = NSEvent.mouseLocation, frame = panel.frame
        while let event = NSApp.nextEvent(matching: [.leftMouseDragged, .leftMouseUp], until: .distantFuture, inMode: .eventTracking, dequeue: true) {
            let pointer = NSEvent.mouseLocation
            panel.setFrame(Self.stretched(frame, by: CGSize(width: pointer.x - start.x, height: start.y - pointer.y)), display: true)
            if event.type == .leftMouseUp { break }
        }
        if defaults === UserDefaults.standard { panel.saveFrame(usingName: Self.window) }
    }

    static let smallest = CGSize(width: 400, height: 260), largest = CGSize(width: 1400, height: 1300)
    static func stretched(_ frame: CGRect, by change: CGSize) -> CGRect {
        let width = min(max(frame.width + change.width, smallest.width), largest.width), height = min(max(frame.height + change.height, smallest.height), largest.height)
        return CGRect(x: frame.minX, y: frame.maxY - height, width: width, height: height)
    }

    /// Over the notch: the middle of a screen's top edge.
    static func isHome(_ point: CGPoint, screens: [CGRect] = NSScreen.screens.map(\.frame)) -> Bool {
        screens.contains { abs(point.x - $0.midX) <= 160 && point.y <= $0.maxY + 1 && point.y >= $0.maxY - 44 }
    }

    private func makePanel() -> NotePanel {
        let panel = NotePanel(contentRect: CGRect(origin: CGPoint(x: -10000, y: 0), size: Self.size),
                              styleMask: [.borderless, .nonactivatingPanel, .resizable], backing: .buffered, defer: false)
        panel.onSwipe = { [weak self] in self?.turn($0) }
        panel.onGrab = { [weak self] in self?.follow() }
        panel.onKeys = { [weak self] in self?.pressed($0) ?? false }
        panel.onEscape = { [weak self] in self?.escaped() ?? false }
        panel.level = .floating
        // Said outright: left alone, macOS lets clicks through where it takes a clear window to be see-through, and that was
        // nearly all of the pad (user's reports, 2026-12-31).
        panel.ignoresMouseEvents = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.sharingType = .none  // never in screenshots or screen sharing, as the notch
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.minSize = Self.smallest
        if defaults === UserDefaults.standard { panel.setFrameAutosaveName(Self.window) }
        return panel
    }

    // MARK: What a line does

    /// Return on `line`: "timer 10 min" starts Deckhand's timer, "paste" alone collects what's copied next. True: that was all of it.
    private func entered(_ line: String, first: Bool, by box: NoteTextBox) -> Bool {
        guard !box.isCode else { return false }
        if let clock = PadPage.timer(line) {
            start(clock)
            return false
        }
        guard out, let between = PadPage.paste(line), let range = box.line else { return false }
        box.insertText("", replacementRange: range)
        self.between = between
        collect(!collecting)  // "paste" again stops
        return true
    }

    private func start(_ wanted: PadPage.Clock) {
        let clock = NotchTimerClock.shared
        switch wanted {
        case .pause: return clock.startOrPause()
        case .stop: return clock.reset()
        case .restart:
            let (mode, length) = (clock.mode, clock.length)
            clock.reset()
            clock.mode = mode
            clock.length = length
            return clock.start()
        default: break
        }
        guard !clock.running else { return ToolHooks.say("a timer is running already") }
        clock.reset()
        switch wanted {
        case .countdown(let seconds): (clock.mode, clock.length) = (.timer, seconds)
        case .pomodoro: clock.mode = .pomodoro
        default: clock.mode = .stopwatch
        }
        clock.start()
        ToolHooks.say("timer started")
    }

    func collect(_ on: Bool) { collecting = on }

    /// Something was copied; passwords and the like never get here (`ClipboardHistory.secret`).
    func copied(_ text: String) {
        guard collecting, out, !note.isTyping else { return }  // not what's copied off the page itself
        let there = note.text, joined = between == "\n" || there.isEmpty || there.hasSuffix("\n")
        let words = NoteEditing.pasted(text, on: there).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !joined else { return append(words) }
        if let box = note.textView { box.replaceAll(with: there + between + words) } else { note.text = there + between + words }
    }

    private func append(_ text: String) {
        if let box = note.textView { box.replaceAll(with: NoteEditing.adding(text, to: box.string)) } else { note.text = NoteEditing.adding(text, to: note.text) }
    }

    // MARK: The window

    /// See-through, and no keys reach it, until it's clicked (user's ask, 2026-12-29); so again once something else is.
    final class NotePanel: NSPanel {
        static let resting: CGFloat = 0.6
        private(set) var awake = false
        var onSwipe: (Int) -> Void = { _ in }
        var onGrab: () -> Void = {}
        var onKeys: (NSEvent) -> Bool = { _ in false }
        var onEscape: () -> Bool = { false }
        private var swipe = SwipeGesture(), lastWheel: TimeInterval = 0, held: [NSEvent] = []
        override var canBecomeKey: Bool { awake }

        override func sendEvent(_ event: NSEvent) {
            if event.type == .leftMouseDown {
                let at = event.locationInWindow, grabbed = moves(from: at)
                wake()
                let moved = grabbed && dragged(event)
                Log.app.info("Pad: press at \(Int(at.x)), \(Int(self.frame.height - at.y)) \(moved ? "moves it" : grabbed ? "was a click" : "goes straight on", privacy: .public)")
                if moved { return onGrab() }
            }
            if event.type == .scrollWheel { return scrolled(event) }
            if event.type == .keyDown, event.keyCode == 53, onEscape() { return }
            super.sendEvent(event)
        }

        static let strip: CGFloat = 38
        /// Where the strip's icons start.
        var iconsFrom = CGFloat.infinity
        /// What it's moved by: its title, the paper under the words, and all of it but the icons while see-through (user's
        /// report, 2026-12-31: only its title took a drag). Words are for selecting, the corner for resizing. A press on an
        /// icon is never held back to see if it's a drag: held, real clicks pressed nothing (user's report, 2027-01-02).
        private func moves(from point: CGPoint) -> Bool {
            let view = contentView?.hitTest(point)
            if view is PadHandle.HandleView || point.y >= frame.height - Self.strip && point.x >= iconsFrom { return false }
            if !awake || point.y >= frame.height - Self.strip { return true }
            return (view as? NoteTextBox)?.isBlank(at: point) == true
        }

        /// Waits for the press to become a drag. Let go before that, it's a click: it goes on, its end with it.
        private func dragged(_ press: NSEvent) -> Bool {
            while let event = NSApp.nextEvent(matching: [.leftMouseDragged, .leftMouseUp], until: .distantFuture, inMode: .eventTracking, dequeue: true) {
                if event.type == .leftMouseUp {
                    NSApp.postEvent(event, atStart: true)
                    return false
                }
                if hypot(event.locationInWindow.x - press.locationInWindow.x, event.locationInWindow.y - press.locationInWindow.y) > 4 { return true }
            }
            return false
        }

        /// Sideways, by trackpad or mouse wheel, as the notch's cards; the rest is the words'. They get none of it until it's
        /// clear which, so their scroll view can't start on a swipe (user's report, 2027-01-01: swiping did nothing).
        private func scrolled(_ event: NSEvent) {
            guard event.momentumPhase.isEmpty else { return super.sendEvent(event) }
            var began = event.phase == .began
            if event.phase.isEmpty {
                began = event.timestamp - lastWheel > SwipeGesture.wheelRest
                lastWheel = event.timestamp
            }
            let ended = event.phase == .ended || event.phase == .cancelled, unit = event.hasPreciseScrollingDeltas ? 1 : SwipeGesture.wheelLine
            let wasSideways = swipe.isSideways && !began
            let step = swipe.add(deltaX: Double(event.scrollingDeltaX) * unit, deltaY: Double(event.scrollingDeltaY) * unit, began: began, ended: ended)
            if let step {
                Log.app.info("Pad: swiped \(step > 0 ? "on" : "back", privacy: .public)")
                onSwipe(step)
            }
            if swipe.isSideways || wasSideways { return held = [] }
            held.append(event)
            guard ended || !swipe.isUndecided else { return }
            for event in held { super.sendEvent(event) }
            held = []
        }

        override func performKeyEquivalent(with event: NSEvent) -> Bool { onKeys(event) || super.performKeyEquivalent(with: event) }

        func wake() {
            guard !awake || !isKeyWindow else { return }
            awake = true
            makeKeyAndOrderFront(nil)
            contentView?.layoutSubtreeIfNeeded()  // just made, its words aren't there yet
            if let box = contentView.flatMap(Self.box) { makeFirstResponder(box) }
            fade(to: 1)
        }

        func rest() {
            awake = false
            // Solid for those who ask macOS for less see-through.
            fade(to: NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency ? 1 : Self.resting)
        }

        override func resignKey() {
            super.resignKey()
            rest()
        }

        private func fade(to alpha: CGFloat) {
            guard isVisible, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return alphaValue = alpha }
            NSAnimationContext.runAnimationGroup { $0.duration = 0.15; animator().alphaValue = alpha }
        }

        private static func box(in view: NSView) -> NoteTextBox? {
            view as? NoteTextBox ?? view.subviews.lazy.compactMap(box).first
        }
    }

    /// The click that wakes the pad also presses what's under it: a button, a box to tick.
    private final class PadHostingView<Content: View>: NSHostingView<Content> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
}

/// What's dragged: the heading and the corner of Inventory's note (pulled out of it), the pad's corner (resized).
struct PadHandle: NSViewRepresentable {
    var onClick: () -> Void = {}
    let onDrag: () -> Void
    func makeNSView(context: Context) -> HandleView { HandleView() }
    func updateNSView(_ view: HandleView, context: Context) { (view.onClick, view.onDrag) = (onClick, onDrag) }

    final class HandleView: NSView {
        var onClick: () -> Void = {}
        var onDrag: () -> Void = {}
        private var start: CGPoint?
        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { start = event.locationInWindow }
        override func mouseUp(with event: NSEvent) {
            if start != nil { onClick() }
            start = nil
        }
        override func mouseDragged(with event: NSEvent) {
            guard let start, hypot(event.locationInWindow.x - start.x, event.locationInWindow.y - start.y) > 4 else { return }
            self.start = nil
            TakeMeThere.say?(nil)
            withExtendedLifetime(self) { onDrag() }
        }
    }
}

/// Side by side on one sheet: the page coming pushes the one leaving. The way is asked as it turns; `.move(edge:)` keeps
/// the way of the turn before for the page leaving, and the two crossed.
private struct PageSlide: Transition {
    let pads: PadController
    func body(content: Content, phase: TransitionPhase) -> some View {
        let width = pads.panel?.frame.width ?? PadController.size.width
        content.offset(x: phase.value * (pads.forward ? -width : width))
    }
}

struct PadView: View {
    let pads: PadController
    var grows = false
    @State private var status: String?
    @State private var small = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let page = pads.pad.page, count = pads.pad.pages.count
        VStack(spacing: 0) {
            header(count).frame(height: PadController.NotePanel.strip)
            ZStack(alignment: .topLeading) {
                if let over = pads.over {
                    Group {
                        switch over {
                        case .help: PadGuide { pads.add($0) }
                        case .search: PadSearch(pads: pads)
                        }
                    }
                    .background(LinedPage(top: nil, sheet: LinedPage.shelf, tiled: true))
                    .transition(reduceMotion ? .identity : .move(edge: .bottom))
                    .zIndex(1)
                } else {
                    words(page)
                        .id(page.id)
                        .transition(PageSlide(pads: pads))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .clipped()
            .overlay(alignment: .bottomTrailing) { corner }
        }
        .foregroundStyle(LinedPage.ink)
        // Inventory's own page, larger (user's ask, 2026-12-31: not the floating note's yellow).
        .background(LinedPage(top: nil, sheet: LinedPage.shelf, tiled: true))
        .environment(\.colorScheme, .light)
        .clipShape(RoundedRectangle(cornerRadius: Look.Corner.card, style: .continuous))
        .scaleEffect(grows && small && !reduceMotion ? 0.6 : 1, anchor: .topLeading)
        .onAppear { withAnimation(Look.Motion.grow) { small = false } }
    }

    private func words(_ page: NotePad.Page) -> some View {
        ZStack(alignment: .topLeading) {
            NoteTextView(note: pads.note(of: page), size: pads.textSize) { _ in }
            if page.text.isEmpty {
                Text("Write anything. ? shows how it works")
                    .font(.system(size: 14, design: .monospaced))
                    .foregroundStyle(LinedPage.ink.opacity(0.6))
                    .padding(.leading, NoteTextBox.left).padding(.top, 5)
                    .allowsHitTesting(false)
            }
        }
        .background(LinedPage(top: nil, sheet: LinedPage.shelf, tiled: true))
    }

    /// Three pen strokes across the corner: drag it to resize.
    private var corner: some View {
        Path { path in
            for step in [5.0, 10, 15] { path.move(to: CGPoint(x: 17 - step, y: 17)); path.addLine(to: CGPoint(x: 17, y: 17 - step)) }
        }
        .stroke(LinedPage.heading, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
        .frame(width: 26, height: 26)
        .overlay { PadHandle { pads.stretch() }.pointerStyle(.frameResize(position: .bottomTrailing))}
        .modifier(HoverHint(word: "resize"))
        .accessibilityHidden(true)
    }

    private func header(_ count: Int) -> some View {
        HStack(spacing: 6) {
            HStack(spacing: 0) {
                LinedPage.heading(pads.over == .help ? "How it works" : pads.over == .search ? "Find a page" : status ?? (count == 1 ? "Note" : "Note \(pads.pad.at + 1) of \(count)"))
                Spacer(minLength: 0)
            }
            .padding(.leading, 13)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .pointerStyle(.grabIdle)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { pads.panel?.iconsFrom = $0 }
            if pads.over != nil {
                NotchHeaderIcon(symbol: "xmark", label: "Back to the page", hint: "back") { pads.show(nil) }
            } else {
                if pads.collecting {
                    Button("Collecting · stop") { pads.collect(false) }
                        .buttonStyle(PlayerPressStyle())
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 8).frame(height: 22)
                        .background(LinedPage.heading.opacity(0.15), in: Capsule())
                }
                NotchHeaderIcon(symbol: "list.bullet", label: "Bullet this line", hint: "bullet") { pads.note.onCaret(NoteEditing.toggleBullet) }
                NotchHeaderIcon(symbol: "checklist", label: "Checkbox on this line", hint: "checkbox") { pads.note.onCaret(NoteEditing.toggleCheckbox) }
                NotchHeaderIcon(symbol: "doc.on.doc", label: "Copy this page", hint: "copy") { if pads.note.copy() { flash("copied") } }
                NotchHeaderIcon(symbol: "note.text.badge.plus", label: "Send to Notes", hint: "notes") {
                    Task { if let said = await pads.note.sendToNotes(saying: { status = $0 }) { flash(said) } }
                }
                if !pads.pad.bin.isEmpty {
                    NotchHeaderIcon(symbol: "arrow.uturn.backward", label: "Bring back the last page thrown away", hint: "undo", action: pads.bringBack)
                }
                NotchHeaderIcon(symbol: "trash", label: "Throw this page away", hint: "delete", action: pads.discard)
                NotchHeaderIcon(symbol: "plus", label: "New page", hint: "new") { pads.add() }
                NotchHeaderIcon(symbol: "magnifyingglass", label: "Find a page", hint: "find") { pads.show(.search) }
                NotchHeaderIcon(symbol: "questionmark.circle", label: "How it works", hint: "help") { pads.show(.help) }
            }
            NotchHeaderIcon(symbol: "tray.and.arrow.down", label: "Back to Inventory", hint: "back to the inventory", action: pads.putBack)
        }
        .padding(.trailing, 12)
    }

    private func flash(_ text: String) {
        status = text
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.6))
            if status == text { status = nil }
        }
    }
}

/// Through every page, newest first: ↑ and ↓ choose, Return opens; with nothing found, Return starts a page with the words.
struct PadSearch: View {
    let pads: PadController
    @State private var words = ""
    @State private var chosen = 0
    @FocusState private var focused: Bool

    var body: some View {
        let found = pads.pad.search(words)
        VStack(spacing: 0) {
            TextField("Find in your pages", text: $words)
                .textFieldStyle(.plain).font(.system(size: 14, design: .monospaced))
                .focused($focused)
                .padding(.horizontal, 13).frame(height: 33)
                .overlay(alignment: .bottom) { LinedPage.rule.frame(height: 1) }
                .onKeyPress(.downArrow) { chosen = min(chosen + 1, max(found.count - 1, 0)); return .handled }
                .onKeyPress(.upArrow) { chosen = max(chosen - 1, 0); return .handled }
                .onSubmit { found.indices.contains(chosen) ? open(found[chosen].id) : words.isEmpty ? pads.show(nil) : pads.add(words) }
                .onChange(of: words) { chosen = 0 }
            if found.isEmpty {
                Text(words.isEmpty ? "No pages yet" : "Nothing found. Return starts a page with it")
                    .font(.system(size: 13)).foregroundStyle(LinedPage.ink.opacity(0.7)).padding(13)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(found.enumerated()), id: \.element.id) { index, page in
                        let lines = page.text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                        // The line it was found on, or the second.
                        let first = words.split(separator: " ").first.map(String.init)
                        let about = first.flatMap { word in lines.dropFirst().first { $0.localizedStandardContains(word) } } ?? lines.dropFirst().first
                        Button { open(page.id) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(lines.first ?? "").font(.system(size: 14, weight: .semibold, design: .monospaced)).lineLimit(1)
                                if let about { Text(about).font(.system(size: 12, design: .monospaced)).foregroundStyle(LinedPage.ink.opacity(0.7)).lineLimit(1) }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 13).padding(.vertical, 7)
                            .background(LinedPage.heading.opacity(index == chosen ? 0.12 : 0))
                            .contentShape(Rectangle())
                            .overlay(alignment: .bottom) { LinedPage.rule.frame(height: 1) }
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(index == chosen ? .isSelected : [])
                    }
                }
            }
            .scrollIndicators(.never)
        }
        .onAppear { focused = true }
    }

    private func open(_ id: UUID) {
        pads.open(id)
        pads.show(nil)
    }
}

/// How the pad works on one page: three things to do, then what to type and what comes of it. An example clicked is a page to try it on.
struct PadGuide: View {
    let onTry: (String) -> Void

    static let moves: [(symbol: String, does: String, gives: String)] = [
        ("hand.draw", "Swipe sideways", "the next page, or a new one"),
        ("arrow.up.and.down.and.arrow.left.and.right", "Drag blank paper", "to move it, or onto the notch"),
        ("arrow.up.left.and.arrow.down.right", "Drag the corner", "larger or smaller"),
        ("photo", "Drop a picture", "writes down the words in it"),
    ]
    /// What to type, what comes of it, and the page that shows it.
    static let examples: [(type: String, gives: String, page: String)] = [
        ("math", "12 * 4 = 48. Click an answer to copy it", "math: dinner\nguests : 6\n18.50 * guests =\nans + 12% =\n10 cm to in\n"),
        ("list", "a box each line. /x at its end ticks it", "list: shop\n☑ Milk\n☐ Eggs\n☐ "),
        ("sum or avg", "adds up every number", "sum: groceries\nMilk 3.50\nEggs 4\nBread 2.80\n"),
        ("count", "lines, words and characters", "count\nHow long is this?\n"),
        ("code: py", "code in colour. ⌘C copies it all", "code: py\ndef hello(name):\n    # say hi\n    print(\"hi\", name)\n"),
        ("timer 10", "Return starts it. Also 3:30, 9am, pomo", "timer 10"),
        ("paste", "Return, then copies land here. Esc stops", "Things I copied\npaste"),
    ]
    /// Anywhere on a page.
    static let typed: [(type: String, gives: String)] = [
        ("- or []", "a bullet or a box, then a space"), ("1.", "a list that counts itself"), ("# Title", "a heading, ## and ### smaller"),
        ("**bold**", "and *italic*, ~~gone~~, __under__"), ("//", "a line left out of the sums"),
    ]
    static let keys: [(type: String, gives: String)] = [
        ("⌘N ⌘D", "a new page, throw this one away"), ("⌘[ ⌘]", "the page before, the one after"), ("⌘1 ⇧⌘1", "to the newest, make this the newest"),
        ("⌘F ⇧⌘F", "find a page, find on this one"), ("⌘+ ⌘−", "larger words, smaller words"), ("⇧⌘M ⇧⌘K", "box, bullet or number, tick it"),
        ("⌘B ⌘I ⌘U", "bold, italic, underlined"), ("⇧⌘H ⌘/", "a heading, leave a line out"), ("⌥↑ ⌥↓", "move the line"),
        ("⌘V ⇧⌘V", "paste plain, paste as it is"), ("⌘Return", "open the link"), ("⌘W", "back to Inventory"),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Self.moves, id: \.does) { move in
                    row(move.does, move.gives) { Image(systemName: move.symbol).font(.system(size: 13, weight: .semibold)) }
                }
                title("Type one of these first. Click one to try it.")
                ForEach(Self.examples, id: \.type) { example in
                    Button { onTry(example.page) } label: {
                        row(example.type, example.gives, typed: true) { Image(systemName: "arrow.up.right").font(.system(size: 11, weight: .bold)) }
                    }
                    .buttonStyle(GuideRowStyle())
                    .accessibilityHint("Opens a page to try it on")
                }
                more("Anywhere on a page", Self.typed)
                more("Keys", Self.keys)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.never)
    }

    private func title(_ words: String) -> some View {
        Text(words).font(.system(size: 13, weight: .semibold)).foregroundStyle(LinedPage.heading)
            .padding(.horizontal, 13).padding(.top, 16).padding(.bottom, 4)
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private func more(_ words: String, _ rows: [(type: String, gives: String)]) -> some View {
        title(words)
        ForEach(rows, id: \.type) { item in row(item.type, item.gives, typed: true) { EmptyView() } }
    }

    private func row(_ does: String, _ gives: String, typed: Bool = false, @ViewBuilder icon: () -> some View) -> some View {
        HStack(spacing: 10) {
            icon().foregroundStyle(LinedPage.heading).frame(width: 20)
            Text(does).font(.system(size: 14, weight: .bold, design: typed ? .monospaced : .default)).frame(width: 116, alignment: .leading)
            Text(gives).font(.system(size: 13)).foregroundStyle(typed ? Color(hex: NoteTextBox.answerHex) : LinedPage.ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 13)
        .frame(minHeight: 33)
        .contentShape(Rectangle())
        .overlay(alignment: .bottom) { LinedPage.rule.frame(height: 1) }
        .accessibilityElement(children: .combine)
    }

    private struct GuideRowStyle: ButtonStyle {
        @State private var hovering = false
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .background(LinedPage.heading.opacity(configuration.isPressed ? 0.16 : hovering ? 0.08 : 0))
                .onHover { hovering = $0 }
                .pointerStyle(.link)
        }
    }
}

/// What the note's buttons do, in Inventory and on the pad.
extension NotchController.Note {
    /// The page as it reads, its answers too.
    private var written: String { PadPage.written(text, rates: UnitsModel.shared.rates) }

    /// A list button: acts on the line the caret is on (the end, if the note isn't being typed in).
    func onCaret(_ edit: (String, Int) -> NoteEditing.Edit) {
        guard let box = textView else { return }
        let caret = box.window?.firstResponder === box ? box.selectedRange().location : (text as NSString).length
        box.apply(edit(text, caret))
        box.window?.makeFirstResponder(box)
    }

    func copy() -> Bool {
        guard !text.isEmpty else {
            ToolHooks.say("nothing to copy yet")  // silent, the button looked broken (user's report, 2027-01-02)
            return false
        }
        NSPasteboard.general.clearContents()
        return NSPasteboard.general.setString(written, forType: .string)
    }

    /// What came of it; nil with nothing to send.
    func sendToNotes(saying: (String) -> Void) async -> String? {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            ToolHooks.say("nothing to send yet")
            return nil
        }
        saying("sending…")
        do {
            _ = try await ActionExecutor.run(.makeNote(written))
            return "sent to Notes"
        } catch { return "couldn't reach Notes" }
    }
}
