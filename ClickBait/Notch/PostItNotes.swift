import AppKit
import ClickBaitCore
import SwiftUI

/// Post-its over any app, from Toolbox's Desk (user's ask, 2027-01-02: "different from the notepad in inventory… just
/// simple post-it notes"). Each has a title and words, folds down to its title, is resized by its corner, and is gone
/// for good once closed: nothing here is ever written to disk, and none of it is the pad's (`PadController`).
@MainActor @Observable
final class PostItNotes {
    static let shared = PostItNotes()
    private(set) var notes: [PostIt] = []
    @ObservationIgnored private var panels: [UUID: PostItPanel] = [:]
    nonisolated static let size = CGSize(width: 260, height: 220), smallest = CGSize(width: 180, height: 120), largest = CGSize(width: 900, height: 900)
    nonisolated static let strip: CGFloat = 32

    @MainActor @Observable
    final class PostIt: Identifiable {
        let id = UUID()
        var title = ""
        var text = ""
        fileprivate(set) var folded = false
        /// Its height before it was folded.
        @ObservationIgnored fileprivate var height = PostItNotes.size.height
        /// What its strip shows with no title: nothing yet, or how its words begin once they're folded away.
        var standIn: String {
            let first = text.split(whereSeparator: \.isNewline).first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
            return folded && !first.isEmpty ? first : "title"
        }
    }

    /// The words or title being typed in: dictation goes there.
    var typing: NSTextView? { panels.values.first(where: \.isKeyWindow)?.firstResponder as? NSTextView }

    /// Another, ready to type in: a little below and right of `other`, or of the last one made.
    func add(beside other: PostIt? = nil) {
        let note = PostIt(), panel = PostItPanel(contentRect: CGRect(origin: .zero, size: Self.size),
                                                 styleMask: [.borderless, .nonactivatingPanel, .resizable], backing: .buffered, defer: false)
        let from = (other ?? notes.last).flatMap { panels[$0.id] }
        let room = (from?.screen ?? NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main)?.visibleFrame ?? .zero
        var frame = CGRect(x: room.maxX - Self.size.width - 24, y: room.maxY - Self.size.height - 24, width: Self.size.width, height: Self.size.height)
        if let from { frame.origin = CGPoint(x: from.frame.minX + 28, y: from.frame.maxY - 28 - frame.height) }
        frame.origin.x = max(min(frame.minX, room.maxX - frame.width), room.minX)
        frame.origin.y = max(min(frame.minY, room.maxY - frame.height), room.minY)
        panel.setFrame(frame, display: false)
        panel.contentView = PostItHost(rootView: PostItView(note: note, notes: self))
        notes.append(note)
        panels[note.id] = panel
        panel.orderFrontRegardless()
        panel.wake()
        Log.app.notice("Post-it: added, \(self.notes.count, privacy: .public) out")
    }

    /// Gone, words and all.
    func close(_ note: PostIt) {
        panels.removeValue(forKey: note.id).map { $0.orderOut(nil); $0.contentView = nil }
        notes.removeAll { $0.id == note.id }
    }

    /// Down to its strip, or back to the size it was; its top stays where it is.
    func fold(_ note: PostIt) {
        guard let panel = panels[note.id] else { return }
        var frame = panel.frame
        if !note.folded { note.height = frame.height }
        let height = note.folded ? note.height : Self.strip
        frame.origin.y += frame.height - height
        frame.size.height = height
        note.folded.toggle()
        // Folded, its edges make it wider but no taller.
        panel.minSize = CGSize(width: Self.smallest.width, height: note.folded ? Self.strip : Self.smallest.height)
        panel.maxSize = CGSize(width: Self.largest.width, height: note.folded ? Self.strip : Self.largest.height)
        panel.setFrame(frame, display: true, animate: panel.isVisible && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }

    func stretch(_ note: PostIt) { panels[note.id]?.stretch(smallest: Self.smallest, largest: Self.largest) }

    #if DEBUG
    func panel(_ note: PostIt) -> NSPanel? { panels[note.id] }
    #endif

    /// See-through, and no keys reach it, until it's clicked; so again once something else is (user's ask, 2026-12-29).
    private final class PostItPanel: NSPanel {
        private var awake = false
        override var canBecomeKey: Bool { awake }

        override init(contentRect: NSRect, styleMask: NSWindow.StyleMask, backing: NSWindow.BackingStoreType, defer flag: Bool) {
            super.init(contentRect: contentRect, styleMask: styleMask, backing: backing, defer: flag)
            level = .floating
            ignoresMouseEvents = false  // said outright, or macOS lets clicks through a clear window
            isOpaque = false
            backgroundColor = .clear
            hasShadow = true
            sharingType = .none  // never in screenshots or screen sharing, as the notch
            collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            hidesOnDeactivate = false
            isReleasedWhenClosed = false
            minSize = PostItNotes.smallest
            maxSize = PostItNotes.largest
        }

        override func sendEvent(_ event: NSEvent) {
            if event.type == .leftMouseDown { wake() }
            super.sendEvent(event)
        }

        func wake() {
            guard !isKeyWindow else { return }
            awake = true
            makeKeyAndOrderFront(nil)
            contentView?.layoutSubtreeIfNeeded()  // just made, its words aren't there yet
            if let words = contentView.flatMap(Self.words) { makeFirstResponder(words) }
            fade(to: 1)
        }

        override func resignKey() {
            super.resignKey()
            awake = false
            // Solid for those who ask macOS for less see-through.
            fade(to: NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency ? 1 : 0.6)
        }

        private func fade(to alpha: CGFloat) {
            guard isVisible, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return alphaValue = alpha }
            NSAnimationContext.runAnimationGroup { $0.duration = 0.15; animator().alphaValue = alpha }
        }

        private static func words(in view: NSView) -> NSTextView? {
            view as? NSTextView ?? view.subviews.lazy.compactMap(words).first
        }
    }

    /// The click that wakes a note also presses what's under it.
    private final class PostItHost<Content: View>: NSHostingView<Content> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
}

struct PostItView: View {
    @Bindable var note: PostItNotes.PostIt
    let notes: PostItNotes

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                // As wide as its words, so the rest of the strip is there to drag it by.
                Text(note.title.isEmpty ? note.standIn : note.title).lineLimit(1).padding(.trailing, 6).hidden()
                    .overlay(alignment: .leading) {
                        TextField("", text: $note.title, prompt: Text(note.standIn).foregroundStyle(Paper.ink.opacity(0.6)))
                            .textFieldStyle(.plain).accessibilityLabel("Title")
                    }
                    .font(.system(size: 13, weight: .bold))
                    .layoutPriority(1)
                Color.clear.frame(minWidth: 28, maxWidth: .infinity, maxHeight: .infinity)
                    .overlay { WindowDragArea().pointerStyle(.grabIdle).accessibilityHidden(true) }
                icon(note.folded ? "chevron.down" : "chevron.up", note.folded ? "Open the note" : "Fold the note", note.folded ? "open" : "fold") { notes.fold(note) }
                icon("plus", "New note", "new") { notes.add(beside: note) }
                icon("xmark", "Close the note, without saving it", "close") { notes.close(note) }
            }
            .padding(.leading, 12).padding(.trailing, 6)
            .frame(height: PostItNotes.strip)
            .background(Color(hex: 0xF3D650))
            if !note.folded {
                TextEditor(text: $note.text)
                    .font(.system(size: 14))
                    .scrollContentBackground(.hidden)
                    .scrollIndicators(.never)
                    .padding(.horizontal, 7).padding(.vertical, 8)
                    .accessibilityLabel("Note")
                    .overlay(alignment: .bottomTrailing) { ResizeCorner(ink: Paper.ink.opacity(0.6)) { notes.stretch(note) } }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(Paper.ink)
        .tint(Paper.ink)
        // A Post-it's yellow with the cards' grain, over the strip too (user's ask, 2026-12-29).
        .background(Color(hex: 0xFCEB7C))
        .overlay {
            if let sheet = PaperGrain.sheet { Image(decorative: sheet, scale: 2).resizable(resizingMode: .tile).allowsHitTesting(false) }
        }
        .environment(\.colorScheme, .light)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func icon(_ symbol: String, _ label: String, _ hint: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .heavy)).frame(width: 24, height: 24).contentShape(Rectangle())
        }
        .buttonStyle(PlayerPressStyle())
        .modifier(HoverHint(word: hint))
        .accessibilityLabel(label)
    }
}

/// Three pen strokes across a note's corner: drag it to resize.
struct ResizeCorner: View {
    let ink: Color
    let onDrag: () -> Void

    var body: some View {
        Path { path in
            for step in [5.0, 10, 15] { path.move(to: CGPoint(x: 17 - step, y: 17)); path.addLine(to: CGPoint(x: 17, y: 17 - step)) }
        }
        .stroke(ink, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
        .frame(width: 26, height: 26)
        .overlay { PadHandle(onDrag: onDrag).pointerStyle(.frameResize(position: .bottomTrailing)) }
        .modifier(HoverHint(word: "resize"))
        .accessibilityHidden(true)
    }
}

extension NSPanel {
    /// Follows the pointer until it's let go, its top left staying where it is.
    func stretch(smallest: CGSize, largest: CGSize) {
        let start = NSEvent.mouseLocation, from = frame
        while let event = NSApp.nextEvent(matching: [.leftMouseDragged, .leftMouseUp], until: .distantFuture, inMode: .eventTracking, dequeue: true) {
            let pointer = NSEvent.mouseLocation
            setFrame(Self.stretched(from, by: CGSize(width: pointer.x - start.x, height: start.y - pointer.y), smallest: smallest, largest: largest), display: true)
            if event.type == .leftMouseUp { break }
        }
    }

    static func stretched(_ frame: CGRect, by change: CGSize, smallest: CGSize, largest: CGSize) -> CGRect {
        let width = min(max(frame.width + change.width, smallest.width), largest.width), height = min(max(frame.height + change.height, smallest.height), largest.height)
        return CGRect(x: frame.minX, y: frame.maxY - height, width: width, height: height)
    }
}
