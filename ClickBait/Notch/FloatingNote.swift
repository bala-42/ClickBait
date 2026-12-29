import AppKit
import SwiftUI

/// Inventory's note in a small window over everything, full-screen apps too (a tool in Toolbox;
/// user's ask, 2026-12-25), and as many more as its + adds (2026-12-29). The first is the same text
/// as Inventory's: either one edits it. The others are kept here, and only float.
@MainActor @Observable
final class FloatingNote {
    static let shared = FloatingNote()
    /// Any of them.
    var shown: Bool { !out.isEmpty }
    private var out: Set<String> = []
    @ObservationIgnored private var panels: [String: NotePanel] = [:]
    @ObservationIgnored private var notes: [String: NotchController.Note] = [:]
    @ObservationIgnored private let defaults: UserDefaults
    private static let key = "floatingNotes", first = "FloatingNote"

    /// One added by a +.
    struct Extra: Codable, Equatable { let id: String; var text: String }
    @ObservationIgnored private(set) var extras: [Extra] {
        didSet { defaults.set(try? JSONEncoder().encode(extras), forKey: Self.key) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        extras = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([Extra].self, from: $0) } ?? []
    }

    /// The one being typed in: dictation goes into it.
    var typing: NoteTextBox? { notes.values.first(where: \.isTyping)?.textView }

    /// All of them, or none.
    func toggle(_ note: NotchController.Note) {
        if shown { return out.forEach(hide) }
        show(note, id: Self.first)
        for extra in extras { show(self.note(extra), id: extra.id) }
    }

    /// Another, a little below and right of the one whose + it was, ready to type in.
    func add(from id: String) {
        let extra = Extra(id: "\(Self.first)-\(UUID().uuidString)", text: "")
        extras.append(extra)
        show(note(extra), id: extra.id, beside: panels[id]?.frame)
        panels[extra.id]?.wake()
    }

    private func note(_ extra: Extra) -> NotchController.Note {
        NotchController.Note(text: extra.text) { [weak self] text in
            guard let self, let index = extras.firstIndex(where: { $0.id == extra.id }) else { return }
            extras[index].text = text
        }
    }

    private func show(_ note: NotchController.Note, id: String, beside other: CGRect? = nil) {
        let panel = panels[id] ?? Self.makePanel(id)
        (panels[id], notes[id]) = (panel, note)
        panel.contentView = NoteHostingView(rootView: FloatingNoteView(note: note, onAdd: { [weak self] in self?.add(from: id) }) { [weak self] in self?.hide(id) })
        if let other { panel.setFrame(other.offsetBy(dx: 28, dy: -28), display: false) }
        // Where it was left, unless that display is gone.
        if !NSScreen.screens.contains(where: { $0.visibleFrame.intersects(panel.frame) }), let room = NSScreen.main?.visibleFrame {
            panel.setFrameOrigin(CGPoint(x: room.maxX - panel.frame.width - 24, y: room.maxY - panel.frame.height - 24))
        }
        panel.rest()
        panel.orderFrontRegardless()
        out.insert(id)
    }

    /// One put away with words on it comes back with the rest; an empty extra one is gone.
    func hide(_ id: String) {
        panels[id]?.orderOut(nil)
        panels[id]?.contentView = nil  // its text view lets go of the note
        (panels[id], notes[id]) = (nil, nil)
        out.remove(id)
        guard extras.contains(where: { $0.id == id && $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else { return }
        extras.removeAll { $0.id == id }
        NSWindow.removeFrame(usingName: id)
    }

    private static func makePanel(_ id: String) -> NotePanel {
        let panel = NotePanel(contentRect: CGRect(x: -10000, y: 0, width: 280, height: 240),
                              styleMask: [.borderless, .nonactivatingPanel, .resizable], backing: .buffered, defer: false)
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.sharingType = .none  // never in screenshots or screen sharing, as the notch
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.minSize = CGSize(width: 200, height: 140)
        panel.setFrameAutosaveName(id)
        return panel
    }

    #if DEBUG
    func panel(_ id: String) -> NotePanel? { panels[id] }
    var ids: Set<String> { out }
    #endif

    /// See-through, and no keys reach it, until it's clicked (user's ask, 2026-12-29); so again once
    /// something else is.
    final class NotePanel: NSPanel {
        static let resting: CGFloat = 0.6
        private(set) var awake = false
        override var canBecomeKey: Bool { awake }

        override func sendEvent(_ event: NSEvent) {
            if event.type == .leftMouseDown { wake() }
            super.sendEvent(event)
        }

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

    /// The click that wakes a note also presses what's under it: its +, its ✕, a box to tick.
    private final class NoteHostingView<Content: View>: NSHostingView<Content> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
}

struct FloatingNoteView: View {
    let note: NotchController.Note
    var onAdd: () -> Void = {}
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: "note.text").font(.system(size: 13, weight: .semibold))
                    Text("Note").font(.system(size: 13, weight: .bold))
                    Spacer()
                }
                .padding(.leading, 12)
                .frame(maxHeight: .infinity)
                // Picked up by its strip: SwiftUI kept the drags the window should have had.
                .overlay { WindowDragArea().pointerStyle(.grabIdle).accessibilityHidden(true) }
                button("plus", "New note", onAdd)
                button("xmark", "Hide the note", onClose)
            }
            .padding(.trailing, 4)
            .frame(height: 28)
            .background(Color(hex: 0xF3D650))
            NoteTextView(note: note) { _ in }.padding(.top, 4)
        }
        .foregroundStyle(Paper.ink)
        // A Post-it's yellow with the cards' grain, over the strip too (user's ask, 2026-12-29).
        .background(Color(hex: 0xFCEB7C))
        .overlay {
            // Tiled: the note can be made larger than the grain's sheet.
            if let sheet = PaperGrain.sheet { Image(decorative: sheet, scale: 2).resizable(resizingMode: .tile).allowsHitTesting(false) }
        }
        .environment(\.colorScheme, .light)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func button(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .heavy)).frame(width: 22, height: 22).contentShape(Rectangle())
        }
        .buttonStyle(PlayerPressStyle())
        .accessibilityLabel(label)
    }
}
