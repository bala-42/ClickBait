import AppKit
import ClickBaitCore
import SwiftUI

/// The pop-up by the companion: Lookup's chat in a window of its own (user's ask, 2026-12-27), made of
/// Lookup's parts: the blue strip, the gel bubbles, the white field, on the dotted panel. It springs
/// in from the companion's corner.
struct ChatView: View {
    let model: ChatModel

    static let width: CGFloat = 520
    /// The strip's symbol, from the card's top-left (y down): it opens on the companion's triangle.
    static let logoCenter = CGPoint(x: 42, y: 29)
    private static let maxTranscriptHeight: CGFloat = 380
    @State private var transcriptHeight: CGFloat = 0
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: DeckLayout.corner, style: .continuous)
        VStack(spacing: 0) {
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
        .onGeometryChange(for: CGSize.self) { $0.size } action: { model.cardSize = $0 }
        // Grows from half size at the companion; the fade is the window's (animated by the
        // window server, smooth even while ClickBait is busy). Scaling the whole blurred card
        // up from 8% redrew too much per frame and stuttered.
        .scaleEffect(shown && !model.isClosing && !model.isTucked ? 1 : (reduceMotion ? 1 : 0.5),
                     anchor: model.companionAnchor)
        .onAppear {
            // A beat later: the card has measured itself and knows where the companion is.
            DispatchQueue.main.async {
                withAnimation(reduceMotion ? .easeOut(duration: 0.15) : Look.Motion.reveal) { shown = true }
            }
        }
        .animation(.easeIn(duration: 0.18), value: model.isClosing)
        // Tucks away quickly; comes back with the same spring it opened with.
        .animation(model.isTucked ? .easeIn(duration: 0.18)
                   : (reduceMotion ? .easeOut(duration: 0.15) : Look.Motion.reveal),
                   value: model.isTucked)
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
        .followsNewest()
    }
}

/// Keeps a chat at its very end, as a reply is written and once it's done (user's report, 2026-12-26:
/// "why does it not scroll down fully"). It follows the laid-out size: scrolled when the words
/// changed, it went to where the end was before they were laid out, and stopped there.
private struct FollowsNewest: ViewModifier {
    @State private var position = ScrollPosition(edge: .bottom)

    func body(content: Content) -> some View {
        content
            .defaultScrollAnchor(.bottom)
            .scrollPosition($position)
            // Not animated: words arriving mid-scroll left it short of the end.
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentSize.height + $0.contentInsets.bottom - $0.containerSize.height } action: { _, end in
                position.scrollTo(y: max(0, end))
            }
    }
}

extension View {
    func followsNewest() -> some View { modifier(FollowsNewest()) }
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
private struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { DragView() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) {
            window?.performDrag(with: event)
        }
    }
}
