import ClickBaitCore
import SwiftUI

/// Lookup: the notch's own chat (`NotchChat`) straight on the dotted panel, like Messages (user's
/// ask, 2026-12-25): what you ask on the right, Deckhand on the left, in the glossy Aqua gel of the first iChat, the field below.
struct LookupChat<Extras: View>: View {
    let model: NotchController.Model
    @Bindable var chat: ChatModel
    let onWalk: (PendingWalkthrough) -> Void
    let onClose: () -> Void
    /// What every card has beside its ✕.
    @ViewBuilder let extras: Extras
    /// Its parts are in, as Lookup's blue card melts away: the field drops from where it was on the
    /// card, the header comes from above and the bubbles from below.
    @State private var arrived = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let there = arrived || model.still || reduceMotion
        VStack(spacing: 0) {
            header.arriving(there, from: 0, after: 0)
            transcript.arriving(there, from: 26, after: 0.26)
            LookupField(model: model, chat: chat).arriving(there, from: -150, after: 0)
        }
        .onAppear { arrived = true }
        .foregroundStyle(Paper.ink)
        .tint(Paper.ink)  // links
        .frame(width: DeckLayout.card.width)
    }

    /// The card's own strip, where it was, in the card's blue instead of black (user's ask, 2026-12-25).
    private var header: some View {
        VStack(spacing: 0) {
            CardStrip(card: .ask, title: chat.keptNote ?? "LOOKUP", closeLabel: "Back", closeSymbol: "arrow.left", onClose: onClose) {
                if chat.offersLook {
                    // An open eye: it will look at the screen; closed: it won't (user's ask, 2026-11-03).
                    NotchHeaderIcon(symbol: chat.looksAtScreen ? "eye.fill" : "eye.half.closed",
                                    label: chat.looksAtScreen ? "Seeing your screen with the next message — click to stop"
                                        : "Looks at your screen when you ask about it — click to show it with the next message", on: chat.looksAtScreen) {
                        chat.looksAtScreen.toggle()
                    }
                }
                if let clear = chat.onClear, !chat.messages.isEmpty {
                    NotchHeaderIcon(symbol: "square.and.pencil", label: "New chat") {
                        clear()
                        model.tool = nil  // nothing said yet: the card
                    }
                }
                if chat.canKeep {
                    NotchHeaderIcon(symbol: "brain", label: "Remember a line from this answer") { chat.onRemember?() }
                    NotchHeaderIcon(symbol: "square.and.arrow.down", label: "Save this answer as a file") { chat.onSaveAnswer?() }
                }
                extras
            }
        }
        .foregroundStyle(NotchController.Model.Tab.ask.note)
        .environment(\.stripInk, NotchController.Model.Tab.ask.note)
    }

    private var transcript: some View {
        ScrollView { ChatBubbles(chat: chat, onWalk: onWalk) }
            .scrollBounceBehavior(.basedOnSize)
            .followsNewest(chat.messages.last?.id)
            .frame(maxHeight: .infinity)
    }
}

/// What's been said, in Lookup's chat and the pop-up by the companion (`ChatView`) alike.
struct ChatBubbles: View {
    let chat: ChatModel
    var onWalk: (PendingWalkthrough) -> Void = { _ in }

    /// What to try next, under an answer.
    private func suggestion(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 12).frame(height: 28)
                .foregroundStyle(NotchController.Model.Tab.ask.note)
                .overlay(Capsule().strokeBorder(NotchController.Model.Tab.ask.note.opacity(0.7)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    var body: some View {
        VStack(spacing: 12) {
            ForEach(chat.messages) { message in
                if let step = message.step {
                    Label(step.label, systemImage: step == .done ? "checkmark" : "point.topleft.down.to.point.bottomright.curvepath")
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(NotchController.Model.Tab.ask.note)
                        .padding(.leading, 8).padding(.bottom, -6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityLabel(step == .done ? "Worked out" : "Step \(step.label)")
                }
                Group {
                    if let steps = message.walkthrough {
                        WalkthroughNote(steps: steps) { onWalk(steps) }
                    } else if let skill = message.skill {
                        SkillCard(chat: chat, message: message, skill: skill)
                    } else {
                        ChatBubble(mine: message.role == .user) {
                            switch message.role {
                            case .user:
                                VStack(alignment: .leading, spacing: 8) {
                                    if !message.files.isEmpty { AskedFiles(files: message.files) }
                                    Text("\(Text(message.tag.map { message.text.isEmpty ? "/\($0)" : "/\($0) " } ?? "").fontWeight(.bold))\(message.text)").textSelection(.enabled)
                                }
                            case .assistant: AnswerBody(message: message, size: 14)
                            case .error: Label(message.text, systemImage: "exclamationmark.triangle.fill")
                            }
                        }
                    }
                }
                .id(message.id)
                if let options = message.options, !options.isEmpty, message.id == chat.making?.waiting { AnswerPills(options: options) { chat.choose($0) } }
                if !message.sources.isEmpty {
                    // No "Sources:" in the answer (user's ask, 2026-12-27): a small globe has them.
                    CardMenu(name: "Pages this came from", items: message.sources.map { page in
                        .init(title: "\(page.title) (\(page.source.displayName))") { NSWorkspace.shared.open(page.url) }
                    }, pill: false) {
                        Image(systemName: "globe").font(.system(size: 13, weight: .medium))
                            .foregroundStyle(NotchPalette.secondary)
                            .frame(width: 24, height: 20).contentShape(Rectangle())
                    }
                    .fixedSize()
                    .help("Looked up online. Click for the pages")
                    .padding(.leading, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                if message.offersLookUp, message.id == chat.messages.last?.id, let internet = chat.internet {
                    suggestion(internet.isOn ? "Look it up" : "Turn on Internet Mode and look it up", symbol: "globe") { chat.onLookUp?() }
                        .help("Only short search words leave this Mac")
                }
                if message.offersLook, message.id == chat.messages.last?.id {
                    suggestion("Look at my screen", symbol: "eye") { chat.onLook?() }
                        .help("A picture of your screen, seen only by the model on this Mac")
                }
            }
            if chat.isBusy, chat.messages.last?.role != .assistant {
                ChatBubble(mine: false) {
                    HStack(spacing: 8) {
                        Image(systemName: "ellipsis").font(.system(size: 18, weight: .bold)).symbolEffect(.variableColor.iterative)
                        if let doing = chat.doing { Text(doing) }
                    }
                    .frame(height: 17)
                }
                .accessibilityLabel(chat.doing ?? "Thinking…")
            }
        }
        .padding(.horizontal, DeckLayout.page.leading)
        .padding(.vertical, 8)
        .environment(\.resultsInNotch, true)
    }
}

/// The files a question is about, as Finder shows them: one large, several small.
private struct AskedFiles: View {
    let files: [URL]

    var body: some View {
        let shown = files.prefix(5), side: CGFloat = files.count == 1 ? 120 : 64
        HStack(spacing: 8) {
            ForEach(shown, id: \.self) { FileThumbnail(url: $0, side: side).frame(maxWidth: side, maxHeight: side).fixedSize(horizontal: false, vertical: true) }
            if files.count > shown.count { Text("+\(files.count - shown.count)").fontWeight(.semibold) }
        }
        .accessibilityHidden(true)  // their names are under them
    }
}

/// Lookup's chats down the left, like Messages (user's ask, 2026-12-25): on its card only.
/// A click opens one, its pencil renames it, its ✕ (or Clear all) deletes after asking.
struct LookupChats: View {
    let model: NotchController.Model
    @State private var hovered: UUID?
    /// The chats whose ✕ was clicked: gone at Yes.
    @State private var asked: [UUID] = []
    @State private var renaming: UUID?
    @State private var name = ""
    @FocusState private var naming: Bool
    @State private var place = ScrollPosition()
    /// How many are below what shows.
    @State private var below = 0
    private static let step: CGFloat = 48

    var body: some View {
        let chat = model.chat, all = chat.chatList.map(\.id)
        VStack(spacing: 8) {
            Button { chat.onClear?() } label: {
                Label("New chat", systemImage: "square.and.pencil").font(.system(size: 13, weight: .semibold))
                    .frame(maxWidth: .infinity).frame(height: 30)
                    .overlay(Capsule().strokeBorder(Paper.ink.opacity(0.5)))
                    .contentShape(Capsule())
            }
            ScrollView {
                LazyVStack(spacing: 4) { ForEach(chat.chatList) { row($0, shown: $0.id == chat.chat) } }
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.never)  // its gutter made the rows narrower than New chat
            .scrollPosition($place)
            .onScrollGeometryChange(for: Int.self) { max(Int((($0.contentSize.height - $0.visibleRect.maxY) / Self.step).rounded()), 0) } action: { below = $1 }
            // Four looked like all there could be (user's ask, 2027-01-02: "why the limit of 3 chats?").
            if below > 0 {
                Button { withAnimation(Look.Motion.reveal) { place.scrollTo(y: CGFloat(all.count - below) * Self.step) } } label: {
                    Label("\(below) more", systemImage: "arrow.down").font(.system(size: 12, weight: .semibold))
                        .frame(maxWidth: .infinity).frame(height: 20).contentShape(Rectangle())
                }
                .help("Scroll for the rest")
            }
            if all.count > 1 {
                if asked == all { confirm("Delete all?").frame(height: 26) } else {
                    Button { asked = all } label: {
                        Label("Clear all", systemImage: "xmark").font(.system(size: 12, weight: .semibold))
                            .frame(maxWidth: .infinity).frame(height: 26).contentShape(Rectangle())
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(Paper.ink)
        .frame(width: 164)
        .padding(.trailing, 12)
        .overlay(alignment: .trailing) { Rectangle().fill(Paper.ink.opacity(0.25)).frame(width: 1) }
    }

    private func confirm(_ question: String) -> some View {
        AskDelete(question: question) {
            asked.forEach { model.chat.onDelete?($0) }
            asked = []
        } no: { asked = [] }
    }

    private func rename(_ kept: ChatModel.Kept) {
        name = kept.title
        renaming = kept.id
        LookupField.takeNotchKeyboard()
        Task {
            try? await Task.sleep(for: .milliseconds(60))
            naming = true
            model.editing = true  // after the message field let go
        }
    }

    private func finish(save: Bool) {
        guard let id = renaming else { return }
        if save { model.chat.onRename?(id, name) }
        renaming = nil
        model.editing = false
    }

    @ViewBuilder private func row(_ kept: ChatModel.Kept, shown: Bool) -> some View {
        if renaming == kept.id {
            TextField("Name", text: $name)
                .textFieldStyle(.plain).font(.system(size: 13, weight: .semibold))
                .focused($naming)
                .onSubmit { finish(save: true) }
                .onExitCommand { finish(save: false) }
                .onChange(of: naming) { was, now in if was, !now { finish(save: true) } }
                .padding(.horizontal, 8).frame(height: 44)
                .background(Paper.sheet, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .accessibilityLabel("Chat name")
        } else if asked == [kept.id] {
            confirm("Delete?").frame(height: 44)
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Paper.ink.opacity(0.5)))
        } else { tile(kept, shown: shown) }
    }

    private func tile(_ kept: ChatModel.Kept, shown: Bool) -> some View {
        let lit = hovered == kept.id
        return Button {
            model.chat.onPick?(kept.id)
            model.tool = .main
        } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text(kept.title).font(.system(size: 13, weight: .semibold))
                Text(kept.last.replacingOccurrences(of: "\n", with: " ")).font(.system(size: 12)).opacity(0.75)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 8).padding(.trailing, shown || lit ? 50 : 9).padding(.vertical, 4)
            .foregroundStyle(shown ? NotchController.Model.Tab.ask.note : Paper.ink)
            .background(Paper.ink.opacity(shown ? 1 : lit ? 0.14 : 0), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .contentShape(Rectangle())
        }
        .overlay(alignment: .trailing) {
            if shown || lit {
                HStack(spacing: 0) {
                    RowMark(symbol: "pencil", label: "Rename this chat") { rename(kept) }
                    RowMark(symbol: "xmark", label: "Delete this chat") { asked = [kept.id] }
                }
                .foregroundStyle(shown ? NotchController.Model.Tab.ask.note : Paper.ink)
                .padding(.trailing, 4)
            }
        }
        .onHover { hovered = $0 ? kept.id : hovered == kept.id ? nil : hovered }
        .help(kept.title)
        .accessibilityAddTraits(shown ? .isSelected : [])
        .accessibilityAction(named: "Rename this chat") { rename(kept) }
        .accessibilityAction(named: "Delete this chat") { asked = [kept.id] }
    }
}

/// Where you ask, on Lookup's card (`large`) and under its chat: typed or spoken. The first
/// message sent is what turns the card into the chat (user's ask, 2026-12-25).
struct LookupField: View {
    @Bindable var chat: ChatModel
    var large = false
    /// The cursor is in it as soon as it shows.
    let typesAtOnce: Bool
    var takeKeyboard: () -> Void = {}
    var onEditing: (Bool) -> Void = { _ in }
    let send: () -> Void
    @State private var voice: FollowUpPanel.Voice = .ready
    /// The "/" list's chosen one.
    @State private var picked = 0
    @FocusState private var focused: Bool

    var body: some View {
        Group { if large { box } else { gel } }
            .onAppear { if typesAtOnce { type() } }
            .onChange(of: chat.focusRequest) { type() }
            .onChange(of: focused) { _, now in onEditing(now || voice.isBusy) }
            .onChange(of: voice) { _, now in onEditing(focused || now.isBusy) }
            .onChange(of: chat.voiceDrops) { _, _ in if voice == .recording { voice = .ready } }
            .onDisappear {
                if voice == .recording { chat.voice.cancel() }
                onEditing(false)
            }
    }

    static func takeNotchKeyboard() {
        NSApp.windows.first { $0.isVisible && $0.canBecomeKey && $0.level == WindowLayers.notch }?.makeKey()
    }

    /// The panel takes the keyboard, then the field, once it's on screen.
    private func type() {
        takeKeyboard()
        Task {
            try? await Task.sleep(for: .milliseconds(60))
            focused = true
            // After what's there: taking the cursor selects it all, and the next key would replace it.
            try? await Task.sleep(for: .milliseconds(20))
            guard !chat.draft.isEmpty, let field = NSApp.keyWindow?.firstResponder as? NSTextView, field.isEditable else { return }
            field.setSelectedRange(NSRange(location: field.string.utf16.count, length: 0))
        }
    }

    private func input(size: CGFloat, lines: Int, soft: Color) -> some View {
        TextField("", text: $chat.draft, prompt: Text(prompt).foregroundStyle(soft), axis: .vertical)
            .textFieldStyle(.plain)
            .font(.system(size: size))
            .lineLimit(1...lines)
            .focused($focused)
            .onSubmit { submit() }
            .onKeyPress(.tab) {
                guard let skill = offered else { return .ignored }
                pick(skill)
                return .handled
            }
            .onKeyPress(.rightArrow) { move(1) }
            .onKeyPress(.downArrow) { move(1) }
            .onKeyPress(.leftArrow) { move(-1) }
            .onKeyPress(.upArrow) { move(-1) }
            .onChange(of: chat.draft) { picked = 0 }
            .accessibilityLabel("Message Deckhand")
    }

    /// The skills that fit "/…" while it's being typed.
    private var found: [ChatSkill] { ChatSkill.matching(chat.draft, among: chat.skills.all) }
    private var offered: ChatSkill? { found.indices.contains(picked) ? found[picked] : nil }

    private func move(_ by: Int) -> KeyPress.Result {
        guard !found.isEmpty else { return .ignored }
        picked = min(max(picked + by, 0), found.count - 1)
        return .handled
    }

    private func pick(_ skill: ChatSkill) {
        chat.draft = "/\(skill.name) "
        focused = true
    }

    /// Return takes the chosen skill while its name is still being typed; a whole name is sent.
    private func submit() {
        if let skill = offered, chat.draft.lowercased() != "/\(skill.name)" { pick(skill) } else { send() }
    }

    @ViewBuilder private func skills(ink: Color, onInk: Color, onCard: Bool = false) -> some View {
        SkillPills(chat: chat, picked: picked, ink: ink, onInk: onInk, onCard: onCard, pick: pick)
    }

    /// The card's big box, a paler blue: a click anywhere in it types.
    private var box: some View {
        VStack(alignment: .leading, spacing: 12) {
            input(size: 17, lines: 4, soft: Paper.soft).padding(.trailing, 60)  // clear of the button
            skills(ink: Paper.ink, onInk: Paper.sheet, onCard: true)
        }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .paperPanel(Color(hex: 0xD3E2EE), corner: 18)
            .contentShape(Rectangle())
            .onTapGesture { type() }
            .overlay(alignment: .bottomLeading) {
                Button { chat.thinksHarder.toggle() } label: {
                    Label("Think harder", systemImage: chat.thinksHarder ? "lightbulb.fill" : "lightbulb")
                        .font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 12).frame(height: 30)
                        .foregroundStyle(chat.thinksHarder ? Paper.sheet : Paper.ink)
                        .background(chat.thinksHarder ? Paper.ink : Paper.field, in: Capsule())
                        .contentShape(Capsule())
                }
                .modifier(ThinkButton(on: chat.thinksHarder))
                .padding(12)
                // The "/" list has its place while it's up.
                .opacity(found.isEmpty ? 1 : 0).allowsHitTesting(found.isEmpty).accessibilityHidden(!found.isEmpty)
                .overlay(alignment: .leading) {
                    if !found.isEmpty { SkillKeys(several: found.count > 1, ink: Paper.ink).padding(.leading, 16) }
                }
            }
            .overlay(alignment: .topTrailing) {
                if let place = found.firstIndex(of: .creating) {
                    SkillChoice(skill: .creating, on: place == picked, ink: Paper.ink, onInk: Paper.sheet) { pick(.creating) }.padding(12)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                Button { if sends { submit() } else { tapVoice() } } label: {
                    face
                }
                .buttonStyle(PlayerPressStyle())
                .disabled(sends && chat.isBusy)
                .accessibilityLabel(sends ? "Send" : voice == .recording ? "Stop and send" : "Ask by voice")
                .padding(12)
            }
    }

    /// The card's round button: microphone, stop or send; the ring round it is your voice.
    private var face: some View {
        ZStack {
            Circle().fill(NotchController.Model.Tab.ask.note)
            if voice == .recording {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { _ in
                    Circle().stroke(Paper.ink, lineWidth: 2 + 4 * CGFloat(chat.voice.level()))
                }
            }
            if voice == .starting || voice == .transcribing {
                ProgressView().controlSize(.small)
            } else {
                Image(systemName: sends ? "arrow.up" : voice == .recording ? "stop.fill" : "mic.fill")
                    .font(.system(size: 20, weight: .semibold)).foregroundStyle(Paper.ink)
            }
        }
        .frame(width: 52, height: 52)
        .contentShape(Circle())
    }

    private var gel: some View {
        VStack(alignment: .leading, spacing: 8) {
            skills(ink: NotchController.Model.Tab.ask.note, onInk: Color(hex: 0x141518))
                .padding(.horizontal, DeckLayout.page.leading)
            gelField
        }
    }

    private var gelField: some View {
        HStack(spacing: 8) {
            input(size: 14, lines: 4, soft: NotchPalette.tertiary)
            Button { chat.thinksHarder.toggle() } label: {
                Image(systemName: chat.thinksHarder ? "lightbulb.fill" : "lightbulb").font(.system(size: 15, weight: .medium))
                    .foregroundStyle(chat.thinksHarder ? Color(hex: 0x1F6FD0) : AquaInk.color)
                    .frame(width: 24, height: 24).contentShape(Rectangle())
            }
            .modifier(ThinkButton(on: chat.thinksHarder))
            if sends {
                Button { submit() } label: {
                    Image(systemName: "arrow.up")
                }
                .buttonStyle(AquaButtonStyle(blue: true))
                .disabled(chat.isBusy)
                .accessibilityLabel("Send")
            } else {
                VoiceButton(voice: voice, level: chat.voice.level, compact: true, plain: true, action: tapVoice)
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .padding(.vertical, 4)
        .background {
            let shape = RoundedRectangle(cornerRadius: 19, style: .continuous)
            // Aqua's white field, sunk in; its blue ring while you type.
            shape.fill(Color.white.shadow(.inner(color: .black.opacity(0.55), radius: 3, y: 2)))
                .overlay(shape.strokeBorder(Color(hex: 0x767C87), lineWidth: 0.8))
                .overlay(shape.stroke(Color(hex: 0x62B2F6).opacity(focused ? 0.9 : 0), lineWidth: 3))
        }
        .foregroundStyle(AquaInk.color)
        .environment(\.colorScheme, .light)
        .padding(.horizontal, DeckLayout.page.leading)
        .padding(.top, 4)
        .padding(.bottom, 16)
    }

    /// Something's typed and the microphone isn't on: the button sends.
    private var sends: Bool { !voice.isBusy && chat.hasAsk }

    private var prompt: String {
        switch voice {
        case .recording: "Listening… tap stop when you're done"
        case .starting: "Starting the microphone…"
        case .transcribing: "Working out what you said…"
        case .failed(let reason): reason
        case .ready: chat.messages.isEmpty ? "Message" : "Reply"
        }
    }

    /// Voice records until stop, then sends what it heard (still busy: it waits in the field).
    private func tapVoice() {
        switch voice {
        case .starting, .transcribing:
            return
        case .recording:
            voice = .transcribing
            Task { @MainActor in
                switch await chat.voice.finish() {
                case .success(let heard) where heard.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty:
                    voice = .failed("Didn't hear anything. Tap the microphone to try again.")
                case .success(let heard):
                    voice = .ready
                    chat.draft = heard
                    send()
                case .failure(let error):
                    voice = .failed(error.message)
                }
            }
        case .ready, .failed:
            voice = .starting
            if let reason = chat.voice.start() { voice = .failed(reason) } else { voice = .recording }
        }
    }
}

extension LookupField {
    /// Lookup's own, in the notch.
    init(model: NotchController.Model, chat: ChatModel, large: Bool = false) {
        self.init(chat: chat, large: large, typesAtOnce: !large && !model.still, takeKeyboard: Self.takeNotchKeyboard,
                  onEditing: { model.editing = $0 }, send: { model.ask() })
    }
}

private struct ThinkButton: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        content.buttonStyle(.plain)
            .help(on ? "Thinking harder about your next question. Click for a quick answer." : "Think harder about your next question: better at maths, logic and planning, a few seconds slower")
            .accessibilityLabel("Think harder")
            .accessibilityAddTraits(on ? [.isToggle, .isSelected] : .isToggle)
    }
}

/// Mac OS X's Aqua gel, as in the first iChat: a shine along the top, a glow from below, a dark rim.
struct AquaGel<S: Shape>: View {
    let blue: Bool
    let shape: S
    /// The shine's distance from the sides (a bubble's tail sticks out on one).
    var sides = EdgeInsets(top: 1.5, leading: 5, bottom: 0, trailing: 5)
    var pressed = false

    var body: some View {
        let body: [UInt32] = blue ? [0x8CC6F8, 0xA3D5FB, 0xDAF4FF] : [0xB9BEC7, 0xD3D7DE, 0xFBFCFD]
        shape
            .fill(LinearGradient(colors: body.map { Color(hex: $0) }, startPoint: .top, endPoint: .bottom)
                .shadow(.inner(color: Color(hex: blue ? 0x3F86C9 : 0x5B616C).opacity(0.65), radius: 3)))
            .overlay(alignment: .top) {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(LinearGradient(colors: [.white.opacity(0.92), .white.opacity(0.12)], startPoint: .top, endPoint: .bottom))
                    .frame(height: 13)
                    .padding(sides)
            }
            .overlay(shape.stroke(Color(hex: blue ? 0x5597D2 : 0x767C87), lineWidth: 0.8))
            .brightness(pressed ? -0.12 : 0)
            .shadow(color: .black.opacity(0.45), radius: 3, y: 2)
            .accessibilityHidden(true)
    }
}

/// A round gel button.
struct AquaButtonStyle: ButtonStyle {
    var blue = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(AquaInk.color)
            .padding(.horizontal, 8)
            .frame(minWidth: 26).frame(height: 26)
            .background(AquaGel(blue: blue, shape: Capsule(), pressed: configuration.isPressed))
            .opacity(isEnabled ? 1 : 0.5)
            .contentShape(Capsule())
    }
}

enum AquaInk { static let color = Color(hex: 0x0A1626) }

/// A bubble with iChat's curved tail at its bottom corner.
struct BubbleShape: Shape {
    static let tail: CGFloat = 7
    let mine: Bool

    func path(in rect: CGRect) -> Path {
        let right = rect.maxX - Self.tail, low = rect.maxY
        var tail = Path()
        tail.move(to: CGPoint(x: right, y: low - 17))
        tail.addQuadCurve(to: CGPoint(x: rect.maxX, y: low), control: CGPoint(x: right, y: low - 4))
        tail.addQuadCurve(to: CGPoint(x: right - 13, y: low - 4), control: CGPoint(x: right - 5, y: low + 0.5))
        tail.closeSubpath()
        let bubble = Path(roundedRect: CGRect(x: rect.minX, y: rect.minY, width: rect.width - Self.tail, height: rect.height), cornerRadius: 16, style: .continuous)
        let path = bubble.union(tail)
        return mine ? path : path.applying(CGAffineTransform(translationX: rect.minX + rect.maxX, y: 0).scaledBy(x: -1, y: 1))
    }
}

/// A how-to's steps in Lookup, on the walkthrough's lavender mat: "Show me" starts it on the screen.
struct WalkthroughNote: View {
    let steps: PendingWalkthrough
    let onShow: () -> Void

    var body: some View {
        let tone = CompanionTone.tutorial.color, shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        VStack(alignment: .leading, spacing: 8) {
            if let plan = steps.plan, !plan.steps.isEmpty {
                if !plan.intro.isEmpty { Text(plan.intro).font(.system(size: 14, weight: .semibold)) }
                ForEach(Array(plan.steps.enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(index + 1)").font(Paper.hand(20)).foregroundStyle(tone).frame(width: 18)
                        Text(step.instruction).font(.system(size: 14))
                    }
                    .accessibilityElement(children: .combine)
                }
            } else { Text(steps.words ?? "").font(.system(size: 14)) }
            HStack {
                if let app = steps.app { Text("in \(app)").font(.system(size: 13)).foregroundStyle(Paper.soft) }
                Spacer()
                Button(action: onShow) {
                    Label("Show me", systemImage: "cursorarrow.rays").font(.system(size: 14, weight: .bold)).foregroundStyle(Color(hex: 0x141518))
                        .padding(.horizontal, 16).frame(height: 34)
                        .background(tone, in: Capsule())
                }
                .buttonStyle(PlayerPressStyle())
            }
            .padding(.top, 2)
        }
        .foregroundStyle(Paper.ink)
        .fixedSize(horizontal: false, vertical: true)
        .padding(16)
        .frame(width: 450)
        .background { CuttingMat(tone: tone).clipShape(shape) }
        .overlay(shape.strokeBorder(tone.opacity(0.6), lineWidth: 1))
        .environment(\.colorScheme, .dark)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One message in its gel bubble: yours blue on the right, Deckhand's silver on the left.
private struct ChatBubble<Content: View>: View {
    let mine: Bool
    @ViewBuilder let content: Content

    var body: some View {
        let tail = BubbleShape.tail
        content
            .font(.system(size: 14))
            .foregroundStyle(AquaInk.color)
            .fixedSize(horizontal: false, vertical: true)
            .padding(EdgeInsets(top: 9, leading: mine ? 14 : 14 + tail, bottom: 8, trailing: mine ? 14 + tail : 14))
            .background(AquaGel(blue: mine, shape: BubbleShape(mine: mine),
                                sides: EdgeInsets(top: 1.5, leading: mine ? 8 : 8 + tail, bottom: 0, trailing: mine ? 8 + tail : 8)))
            .environment(\.colorScheme, .light)  // dark ink on the gel: code, links, results
            .frame(maxWidth: 450, alignment: mine ? .trailing : .leading)
            .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
    }
}

private extension View {
    func arriving(_ there: Bool, from distance: CGFloat, after delay: Double) -> some View {
        opacity(there ? 1 : 0)
            .offset(y: there ? 0 : distance)
            .animation(.spring(response: 0.4, dampingFraction: 0.8).delay(delay), value: there)
    }
}
