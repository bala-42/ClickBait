import AppKit
import ClickBaitCore
import SwiftUI

/// The chat, in dark Aqua on glass (`AquaChrome.swift`): a see-through, blurred card with a
/// graphite tint, faint pinstripes and a gel header; each question small and grey with its
/// answer as the main text below, a recessed "Ask ClickBait…" capsule with a gel send
/// button, and a spring in from the companion's corner.
/// What's behind the chat, for renders only (Debug): `ImageRenderer` can't draw the
/// window-server blur, so a render blurs this picture instead, the same for every look.
struct ChatBackdrop {
    var image: NSImage
    /// Where the card's top-left sits on the picture, and the picture's size (pt).
    var origin: CGPoint
    var size: CGSize
}

extension EnvironmentValues {
    @Entry var chatBackdrop: ChatBackdrop?
    /// Renders only: show the close button hovered, and code blocks as just copied.
    @Entry var chatRenderHover = false
    @Entry var chatRenderCopied = false
}

struct ChatView: View {
    @Bindable var model: ChatModel
    @Environment(\.chatBackdrop) private var backdrop
    @Environment(\.chatRenderHover) private var renderHover

    static let width: CGFloat = 520
    static let corner: CGFloat = Paper.corner
    nonisolated static let cardSpace = "chatCard"
    /// Header layout, shared with ChatController so the logo can open exactly on the
    /// companion's triangle.
    private static let headerLeading: CGFloat = 16
    private static let headerTop: CGFloat = 12
    private static let headerRowHeight: CGFloat = 20
    /// The logo's centre, measured from the card's top-left (y down).
    static var logoCenter: CGPoint {
        CGPoint(x: headerLeading + headerRowHeight / 2, y: headerTop + headerRowHeight / 2)
    }
    private static let maxTranscriptHeight: CGFloat = 380
    @State private var transcriptHeight: CGFloat = 0
    @State private var shown = false
    @State private var closeHovered = false
    @FocusState private var fieldFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            header
            // Nothing asked yet (a chat opened to type into): no empty space above the field.
            if !model.messages.isEmpty || model.isBusy { transcript }
            inputRow
        }
        .frame(width: Self.width)
        .coordinateSpace(.named(Self.cardSpace))
        // Empty parts of the card drag the window (SwiftUI content would otherwise
        // swallow the mouse-down before the window could move).
        .background { if backdrop == nil { WindowDragArea() } }
        // A dark, blurred, see-through panel (the macOS heads-up material) in dark Aqua.
        .background(PaperSheet())
        .overlay(RoundedRectangle(cornerRadius: Self.corner, style: .continuous).strokeBorder(Paper.ink.opacity(0.15), lineWidth: 1))
        .tint(Paper.pen)  // links
        .clipShape(RoundedRectangle(cornerRadius: Self.corner, style: .continuous))
        .environment(\.colorScheme, .dark)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { model.cardSize = $0 }
        // Grows out of the companion, and shrinks back into it.
        // Grows from half size at the companion; the fade is the window's (animated by the
        // window server, smooth even while ClickBait is busy). Scaling the whole blurred card
        // up from 8% redrew too much per frame and stuttered.
        .scaleEffect((shown || backdrop != nil) && !model.isClosing && !model.isTucked ? 1 : (reduceMotion ? 1 : 0.5),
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
        HStack(spacing: 8) {
            if model.isFlipped {
                closeButton
                keepButtons
                Spacer()
                title
                logo
            } else {
                logo
                title
                Spacer()
                keepButtons
                closeButton
            }
        }
        .frame(height: Self.headerRowHeight)
        .padding(.horizontal, Self.headerLeading)
        .padding(.top, Self.headerTop)
        .padding(.bottom, 4)
        // The gel bar sits behind the header only; the logo's place is unchanged.
        .background { Paper.stripColor }
    }

    private var logo: some View {
        // Deckhand's mark, in the companion's colour while answering; its centre is where the chat
        // lines up with the companion.
        Mark(mood: model.isBusy ? .thinking : .idle, size: 19)
            .frame(width: Self.headerRowHeight, height: Self.headerRowHeight)
            // Measured, not assumed: the chat places itself so this point is on the companion.
            .onGeometryChange(for: CGPoint.self) { proxy in
                let frame = proxy.frame(in: .named(Self.cardSpace))
                return CGPoint(x: frame.midX, y: frame.midY)
            } action: { model.logoOffset = $0 }  // the bubble's window lines up on it
    }

    private var title: some View {
        Text("Deckhand")
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Paper.soft)
    }

    /// Remember a line from this answer, or save the whole chat as a file (C5).
    @ViewBuilder private var keepButtons: some View {
        if let note = model.keptNote {
            Text(note)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Paper.soft)
                .transition(.opacity)
        } else if model.canKeep {
            HStack(spacing: 10) {
                Button { model.onRemember?() } label: { Image(systemName: "brain") }
                    .help("Remember a line from this answer")
                    .accessibilityLabel("Remember a line from this answer")
                Button { model.onSaveAnswer?() } label: { Image(systemName: "square.and.arrow.down") }
                    .help("Save this answer as a file")
                    .accessibilityLabel("Save this answer as a file")
            }
            .buttonStyle(.plain)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Paper.soft)
            .transition(.opacity)
        }
    }

    private var closeButton: some View {
        Button {
            model.onClose?()
        } label: {
            // A small graphite gel button; its ✕ shows on hover, like Aqua's window buttons.
            Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(closeHovered || renderHover ? Paper.ink : Paper.soft)
                .frame(width: 20, height: 20).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { closeHovered = $0 }
        .help("Close (Esc)")
        .accessibilityLabel("Close chat")
    }

    @ViewBuilder private var transcript: some View {
        if backdrop != nil {
            // A render: no AppKit scroll view (ImageRenderer can't draw one).
            transcriptContent
        } else {
            scrollingTranscript
        }
    }

    private var transcriptContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(model.messages) { message in
                MessageRow(message: message).id(message.id)
            }
            if model.isBusy, model.messages.last?.role != .assistant {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Thinking…").font(.system(size: 15)).foregroundStyle(NotchPalette.tertiary)
                }
                .id("busy")
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 4)
        .padding(.bottom, 12)
    }

    private var scrollingTranscript: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(model.messages) { message in
                    MessageRow(message: message).id(message.id)
                }
                if model.isBusy, model.messages.last?.role != .assistant {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("Thinking…").font(.system(size: 15)).foregroundStyle(.secondary)
                    }
                    .id("busy")
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 4)
            .padding(.bottom, 12)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { transcriptHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: min(transcriptHeight, Self.maxTranscriptHeight))
        .followsNewest()
    }

    private var inputRow: some View {
        // Centred: aligned at the bottom, the taller send button left a gap above the text.
        HStack(alignment: .center, spacing: 8) {
            if backdrop != nil {
                // A render: the field's words as text (ImageRenderer can't draw AppKit fields).
                Text(model.draft.isEmpty ? placeholder : model.draft)
                    .font(.system(size: 14))
                    .foregroundStyle(model.draft.isEmpty ? NotchPalette.tertiary : Paper.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                TextField("", text: $model.draft,
                          prompt: Text(placeholder).foregroundStyle(NotchPalette.tertiary), axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14))
                    .foregroundStyle(Paper.ink)
                    .accessibilityLabel(placeholder)
                    .lineLimit(1...4)
                    .focused($fieldFocused)
                    .onSubmit { model.send() }
                    .onChange(of: model.focusRequest) { _, _ in fieldFocused = true }
                    .onAppear { if model.focusRequest > 0 { fieldFocused = true } }
            }
            Button {
                model.send()
            } label: {
                Image(systemName: "arrow.up")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(canSend ? NotchPalette.well : NotchPalette.tertiary)
                    .frame(width: 26, height: 26)
                    .background(canSend ? Paper.pen : Paper.stripColor, in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(!canSend)
            .accessibilityLabel("Send")
        }
        // A recessed capsule, pressed into the glass.
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .padding(.vertical, 7)
        .background {
            let field = RoundedRectangle(cornerRadius: 18, style: .continuous)
            field.fill(NotchPalette.well).overlay(field.stroke(Paper.ink.opacity(0.25), lineWidth: 1))
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
    }

    private var placeholder: String {
        model.messages.isEmpty ? "Ask Deckhand…" : "Ask a follow-up…"
    }

    private var canSend: Bool {
        !model.isBusy && !model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

private struct MessageRow: View {
    let message: ChatModel.Message
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        switch message.role {
        case .user:
            // What was asked: small and grey, the answer below is the main text.
            Text(message.text)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(contrast == .increased ? Paper.ink : Paper.soft)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .padding(.top, 6)
        case .assistant:
            AnswerBody(message: message, size: 15.5).frame(maxWidth: .infinity, alignment: .leading)
        case .error:
            Label(message.text, systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 12))
                .foregroundStyle(CompanionTone.problem)
                .fixedSize(horizontal: false, vertical: true)
        }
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
