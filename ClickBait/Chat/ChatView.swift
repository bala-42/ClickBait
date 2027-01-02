import AppKit
import ClickBaitCore
import SwiftUI

/// The pop-up by the companion: Lookup's chat in a window of its own (user's ask, 2026-12-27), made of
/// Lookup's parts: the blue strip, the gel bubbles, the white field, on the dotted panel. The companion
/// itself turns into it, and back (`ChatMorph`).
struct ChatView: View {
    let model: ChatModel

    static let width: CGFloat = 520
    /// The strip's symbol, from the card's top-left (y down): it opens on the companion's triangle.
    static let logoCenter = CGPoint(x: 42, y: 29)
    private static let maxTranscriptHeight: CGFloat = 380
    @State private var transcriptHeight: CGFloat = 0

    var body: some View {
        card
            .onGeometryChange(for: CGSize.self) { $0.size } action: { model.cardSize = $0 }
            .modifier(ChatMorph(open: model.isGrown ? 1 : 0,
                                size: model.cardSize, companion: model.companionSpot, tone: model.companionTone))
            .animation(.linear(duration: model.isGrown ? ChatMorph.opens : ChatMorph.closes), value: model.isGrown)
    }

    var card: some View {
        let shape = RoundedRectangle(cornerRadius: DeckLayout.corner, style: .continuous)
        return VStack(spacing: 0) {
            header
            // Nothing asked yet (a chat opened to type into): no empty space above the field.
            if model.messages.isEmpty, !model.isBusy { Color.clear.frame(height: 12) } else { transcript }
            LookupField(chat: model, typesAtOnce: model.focusRequest > 0, send: { model.send() })
        }
        .frame(width: Self.width)
        // Empty parts of the card drag the window (SwiftUI content would otherwise
        // swallow the mouse-down before the window could move).
        .background { WindowDragArea() }
        .background { NightDots() }
        .foregroundStyle(Paper.ink)
        .tint(Paper.ink)  // links
        .clipShape(shape)
        .overlay(shape.strokeBorder(.white.opacity(0.15), lineWidth: 1))
        .environment(\.colorScheme, .dark)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var header: some View {
        let blue = NotchController.Model.Tab.ask.note
        return VStack(spacing: 0) {
            CardStrip(card: .ask, title: model.keptNote ?? "LOOKUP", closeLabel: "Close (Esc)", onClose: { model.onClose?() }) {
                if let clear = model.onClear, !model.messages.isEmpty {
                    NotchHeaderIcon(symbol: "square.and.pencil", label: "New chat") { clear() }
                }
                if model.canKeep {
                    NotchHeaderIcon(symbol: "brain", label: "Remember a line from this answer") { model.onRemember?() }
                    NotchHeaderIcon(symbol: "square.and.arrow.down", label: "Save this answer as a file") { model.onSaveAnswer?() }
                }
                if let internet = model.internet { InternetSwitch(internet: internet) }
            }
        }
        .foregroundStyle(blue)
        .environment(\.stripInk, blue)
    }

    private var transcript: some View {
        ScrollView {
            ChatBubbles(chat: model)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { transcriptHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: min(transcriptHeight, Self.maxTranscriptHeight))
        .followsNewest(model.messages.last?.id)
    }
}

/// The companion (`open` 0) turning into the chat (1): one outline all the way, in the chat's own window
/// (user's ask, 2027-01-01: "no i mean it transforms"). The shape is Clipboard's preview's (`CopyOutline`).
/// On the way it's an empty sheet of clear paper, and the chat comes up through it, in its place and at its size
/// (user's ask, 2027-01-02: squeezed and stretched, turning from blue to black in 80 ms, it was hard on the eyes).
/// `open` is time, evenly; each part eases by itself. Nothing behind is blurred: under a moving outline that would stall.
struct ChatMorph: ViewModifier, Animatable {
    nonisolated static let opens = 0.56, closes = 0.44
    var open: CGFloat
    let size: CGSize
    let companion: CGPoint
    let tone: CompanionTone

    nonisolated var animatableData: CGFloat {
        get { open }
        set { open = newValue }
    }

    func body(content: Content) -> some View {
        let open = min(max(open, 0), 1), whole = open >= 1 || size.width < 1
        content
            .opacity(whole ? 1 : CopyMorphView.ramp(open, 0.64, 1))
            .background { if !whole { paper(open) } }
            .clipShape(whole ? AnyShape(Rectangle()) : AnyShape(outline(open)))
            // Its glow, drawn once: blurring it again each frame would stall.
            .background(alignment: .topLeading) {
                if !whole {
                    let rect = rect(open)
                    CompanionTriangle(tone: tone, pulsing: false).position(x: rect.midX, y: rect.midY).opacity(1 - CopyMorphView.ramp(open, 0, 0.2))
                }
            }
    }

    /// At its full size by 0.84, so the last of it is only the chat coming up.
    private func rect(_ open: CGFloat) -> CGRect {
        let side = CompanionTriangle.size, grown = CopyMorphView.ramp(open, 0, 0.84)
        let mix = { (from: CGFloat, to: CGFloat) in from + (to - from) * grown }
        return CGRect(x: mix(companion.x - side / 2, 0), y: mix(companion.y - side / 2, 0), width: mix(side, size.width), height: mix(side, size.height))
    }

    private func outline(_ open: CGFloat) -> CopyOutline { CopyOutline(rect: rect(open), open: open, corner: DeckLayout.corner) }

    /// The companion's colour soaking into clear paper, a little of it left.
    private func paper(_ open: CGFloat) -> some View {
        let clear = CopyMorphView.ramp(open, 0.1, 0.6), outline = outline(open)
        return ZStack {
            outline.fill(Paper.warm).opacity(1 - 0.5 * clear)
            VellumGrain().opacity(clear)
            outline.fill(tone.color).opacity(1 - 0.84 * clear)
        }
        .frame(width: size.width, height: size.height)
    }
}

/// Keeps a chat at its very end, as a reply is written and once it's done (user's report, 2026-12-26:
/// "why does it not scroll down fully"). It follows the laid-out size: scrolled when the words
/// changed, it went to where the end was before they were laid out, and stopped there. Scrolled up by hand it
/// stays put until something new is said: a found file's row grew under the pointer, and each time it was
/// thrown back to the end (user's report, 2027-01-02: "i cannot scroll normally in lookup when i do find").
private struct FollowsNewest<Newest: Equatable>: ViewModifier {
    /// The latest message.
    let newest: Newest
    @State private var position = ScrollPosition(edge: .bottom)
    @State private var atEnd = true

    private struct Place: Equatable { var end: CGFloat, y: CGFloat }

    func body(content: Content) -> some View {
        content
            .defaultScrollAnchor(.bottom)
            .scrollPosition($position)
            // Not animated: words arriving mid-scroll left it short of the end.
            .onScrollGeometryChange(for: Place.self) {
                Place(end: $0.contentSize.height + $0.contentInsets.bottom - $0.containerSize.height, y: $0.contentOffset.y)
            } action: { old, new in
                if new.end == old.end { atEnd = new.y >= new.end - 24 } else if atEnd { position.scrollTo(y: max(0, new.end)) }
            }
            .onChange(of: newest) {
                atEnd = true
                position.scrollTo(edge: .bottom)
            }
    }
}

extension View {
    func followsNewest(_ newest: some Equatable) -> some View { modifier(FollowsNewest(newest: newest)) }
}

/// An answer: its words, code, and what a search found.
struct AnswerBody: View {
    let message: ChatModel.Message
    let size: CGFloat
    @Environment(\.colorSchemeContrast) private var contrast

    /// Tidied markdown blocks plus inline markdown (bold, italics, `code`, links); line breaks kept.
    static func markdown(_ text: String) -> AttributedString { MessageFormat.attributedProse(text) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(MessageFormat.segments(message.text).enumerated()), id: \.offset) { _, segment in
                switch segment {
                case .text(let prose):
                    Text(Self.markdown(prose))
                        .font(.system(size: size, weight: contrast == .increased ? .medium : .regular))
                        .foregroundStyle(Paper.ink)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                case .code(let language, let code):
                    CodeBlock(language: language, code: code)
                }
            }
            if !message.results.isEmpty { SearchResultsView(items: message.results, answer: message.text) }
        }
    }
}

/// An AppKit view that moves its window when dragged. Sits behind the card's content,
/// so it receives clicks on empty areas only.
struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { DragView() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) {
            window?.performDrag(with: event)
        }
    }
}
