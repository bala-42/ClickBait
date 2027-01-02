import ClickBaitCore
import SwiftUI
import Foundation
import Observation

/// What a chat bubble shows. Owned by `ChatController`; its conversation memory lives in
/// `AskCoordinator` and disappears with the bubble.
@MainActor
@Observable
final class ChatModel {
    struct Message: Identifiable, Equatable {
        enum Role: Equatable {
            case user
            case assistant
            case error
        }

        let id = UUID()
        var role: Role
        var text: String
        /// Smart search's finds, shown as a results card under the text (`SearchResultsView`).
        var results: [SmartSearch.Item] = []
        /// Files it's about, shown in the bubble (Lookup, from the drop ring).
        var files: [URL] = []
        /// The "/" skill typed in front of it.
        var tag: String?
        /// A new skill, shown on its card to try, keep or drop (`SkillCard`).
        var skill: ChatSkill?
        /// The card's example: a message, and what the skill really answers to it (nil while it's being written).
        var sample: String?
        var example: String?
        /// The first message about making it.
        var madeFrom: UUID?
        /// Said while making a skill: answers to tap, while it's the latest (none: just said).
        var options: [String]?
        /// Socrates's step with the problem, over his bubble.
        var step: ChatSkill.Step?
        /// Steps it can be walked through (Lookup's how-tos): shown with "Show me".
        var walkthrough: PendingWalkthrough?
        /// The web may know better: shown with "Look it up" (Lookup).
        var offersLookUp = false
        /// It may be about the screen: shown with "Look at my screen" (Lookup).
        var offersLook = false
        /// The pages a looked-up answer came from, behind its small globe (Lookup; not kept).
        var sources: [WebPassage] = []
    }

    var messages: [Message] = []
    var draft = ""
    /// Waiting for (or streaming) a reply: sending is disabled meanwhile.
    var isBusy = false {
        didSet {
            guard oldValue, !isBusy else { return }
            releaseWords()
            onSettled?()
        }
    }
    /// An answer's in, or there won't be one.
    @ObservationIgnored var onSettled: (() -> Void)?
    /// The chat is shrinking away (then its window closes).
    var isClosing = false
    /// Tucked into the companion while an answer is on its way (the panel is hidden but
    /// keeps its place); it grows back out when the answer starts arriving.
    var isTucked = false
    /// The card's out: the companion turns into it, and back, as this changes (`ChatMorph`).
    var isGrown = false
    /// It's growing: a reply's next words wait until it's out. Each new line changed the size it was growing to, and
    /// laying it out dropped frames (user's report, 2027-01-02).
    @ObservationIgnored var holdsWords = false { didSet { if !holdsWords { releaseWords() } } }
    @ObservationIgnored private var heldWords: String?
    /// Where the companion is in the card (from its top left): it turns into the card from there
    /// on opening, and back into the companion there on closing.
    var companionSpot = ChatView.logoCenter
    /// The companion's colour as it turns into the card.
    var companionTone = CompanionTone.idle
    /// Bumped to put the cursor in the text field (a chat opened to type into).
    var focusRequest = 0

    /// The field's microphone, through the dock's recorder (set by the app delegate): start (nil, or
    /// why not), stop and hear, drop, and the loudness for its waveform.
    struct Voice {
        var start: @MainActor () -> String? = { "Deckhand isn't ready." }
        var finish: @MainActor () async -> Result<String, AskCoordinator.CardVoiceError> = {
            .failure(AskCoordinator.CardVoiceError(message: "Deckhand isn't ready."))
        }
        var cancel: @MainActor () -> Void = {}
        var level: @MainActor () -> Float = { 0 }
    }
    @ObservationIgnored var voice = Voice()
    /// Bumped when its recording was stopped for it (`onCardRecordingDropped`).
    var voiceDrops = 0

    /// The question, and the "/" skill it's asked with.
    @ObservationIgnored var onSend: ((String, ChatSkill.Use?) -> Void)?
    @ObservationIgnored var skills = SkillStore.shared
    /// The skill that's on for this whole chat: the field's pill, whose ✕ turns it off.
    var skill: ChatSkill?
    /// Over the next reply.
    @ObservationIgnored private var nextStep: ChatSkill.Step?
    /// The chat's words changed without a question being asked (a skill drafted): time to keep them.
    @ObservationIgnored var onNoted: (() -> Void)?
    /// The notch's chat: its New chat (set) and eye button (`offersLook`); the eye on means a
    /// screenshot goes with the next message.
    @ObservationIgnored var onClear: (() -> Void)?
    /// Lookup's kept chats, the latest first, and the one shown (it's among them once answered).
    /// The pop-up: the Lookup conversation it's also kept as, when the double tap summoned it.
    struct Kept: Identifiable, Equatable { let id: UUID; let title: String; var last = "" }
    var chats: [Kept] = []
    var chat: UUID?
    /// Lookup's column: the kept chats, and the one shown before its first answer too.
    var chatList: [Kept] {
        guard let chat, !messages.isEmpty, !chats.contains(where: { $0.id == chat }) else { return chats }
        return [Kept(id: chat, title: messages.first { $0.role == .user && !$0.text.isEmpty }?.text ?? "Chat", last: isBusy ? "Thinking…" : messages.last?.text ?? "")] + chats
    }
    @ObservationIgnored var onPick: ((UUID) -> Void)?
    @ObservationIgnored var onDelete: ((UUID) -> Void)?
    @ObservationIgnored var onRename: ((UUID, String) -> Void)?
    var offersLook = false
    var looksAtScreen = false
    /// The next question is thought through first (its light bulb).
    var thinksHarder = false
    /// What it's doing before the first words ("looking it up…").
    var doing: String?
    /// The 🔒/🌐 switch, and "Look it up" under an answer.
    @ObservationIgnored var internet: InternetMode?
    @ObservationIgnored var onLookUp: (() -> Void)?
    @ObservationIgnored var onLook: (() -> Void)?
    @ObservationIgnored var onClose: (() -> Void)?
    /// The header's Remember and Save buttons (C5): shown once there's an answer.
    @ObservationIgnored var onRemember: (() -> Void)?
    @ObservationIgnored var onSaveAnswer: (() -> Void)?
    /// Set for a moment after Save or Remember worked ("Saved", "Remembered").
    var keptNote: String?
    var canKeep: Bool { !isBusy && messages.contains { $0.role == .assistant } }
    /// The card's drawn size, so the window can fit it exactly (the space around a
    /// clickable window would otherwise swallow clicks).
    @ObservationIgnored var cardSize: CGSize = .zero {
        didSet { if cardSize != oldValue { onCardSizeChange?() } }
    }
    @ObservationIgnored var onCardSizeChange: (() -> Void)?

    var hasAsk: Bool { !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// False: nothing was said (a skill turned on, or one waiting for its question).
    @discardableResult
    func send() -> Bool {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isBusy else { return false }
        if let making, !text.hasPrefix("/") {
            draft = ""
            makeOn(text, making)
            return true
        }
        switch ChatSkill.read(text, among: skills.all, on: skill, hasAnswer: messages.contains { $0.role == .assistant && $0.skill == nil && $0.options == nil }) {
        case .plain:
            draft = ""
            onSend?(text, nil)
        case .ask(let question, let use, let turnsOn):
            draft = ""
            if let turnsOn { skill = turnsOn }
            nextStep = use.step
            onSend?(question, use)
        case .turnOn(let lasting):
            draft = ""
            skill = lasting
            return false
        case .wait:
            draft = text + " "
            return false
        case .make(let name, let about):
            draft = ""
            make(text, name: name, about: about)
        }
        return true
    }

    // MARK: Making a skill

    /// A skill being made: what it should do, then a few questions, then its card. Over once anything else is said.
    struct Making {
        var name: String?
        var about = ""
        var questions: [ChatSkill.Question] = []
        var answers: [(question: String, answer: String)] = []
        /// How many questions are behind us, skipped ones too.
        var asked = 0
        /// The card being changed in words.
        var changing: Message.ID?
        /// Its first message, so letting the skill go takes all of it away.
        var from: Message.ID?
        /// The question waiting for an answer.
        var waiting: Message.ID?
    }
    private var latestMaking: Making?
    var making: Making? { latestMaking.flatMap { $0.waiting != nil && $0.waiting == messages.last?.id ? $0 : nil } }

    static let skip = "skip", writeIt = "just write it"

    /// "/createaskill …" or "make a skill called /roast that …".
    private func make(_ asked: String, name: String?, about: String) {
        addUser(asked)
        let making = Making(name: name, about: about, from: messages.last?.id)
        if about.isEmpty {
            ask("What should \(name.map { "/" + $0 } ?? "your skill") do? Say it in your own words, or start from one of these.",
                ["critique my writing honestly", "turn my notes into a clear email", "help me plan my week", "explain things with everyday examples"], making)
        } else {
            think(making)
        }
    }

    /// What was typed or tapped while one is being made.
    private func makeOn(_ text: String, _ making: Making) {
        addUser(text)
        var making = making
        let word = text.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " .!"))
        if ["cancel", "never mind", "nevermind", "stop", "forget it"].contains(word) {
            stopMaking()
        } else if let card = making.changing {
            change(card, text, making)
        } else if making.about.isEmpty {
            making.about = text
            if case .make(let name, let about) = ChatSkill.read(text, among: [], hasAnswer: false), !about.isEmpty { (making.name, making.about) = (name ?? making.name, about) }
            think(making)
        } else {
            if word != Self.skip, word != Self.writeIt { making.answers.append((making.questions[making.asked].question, text)) }
            making.asked = word == Self.writeIt ? making.questions.count : making.asked + 1
            askNext(making)
        }
    }

    /// The field's "making a skill ✕", or "never mind".
    func stopMaking() {
        latestMaking = nil
        messages.append(Message(role: .assistant, text: "OK, no skill made.", options: []))
        onNoted?()
    }

    private func ask(_ question: String, _ options: [String], _ making: Making) {
        let message = Message(role: .assistant, text: question, options: options)
        messages.append(message)
        latestMaking = making
        latestMaking?.waiting = message.id
        focusRequest += 1
        onNoted?()
    }

    private func think(_ making: Making) {
        working("thinking what to ask you…", { [skills] in await skills.questions(about: making.about) }) { questions in
            var making = making
            making.questions = questions
            self.askNext(making)
        }
    }

    private func askNext(_ making: Making) {
        guard making.asked < making.questions.count else { return write(making) }
        let next = making.questions[making.asked], left = making.questions.count - making.asked
        ask((making.questions.count > 1 ? "\(making.asked + 1) of \(making.questions.count): " : "") + next.question,
            next.options + [Self.skip] + (left > 1 ? [Self.writeIt] : []), making)
    }

    private func write(_ making: Making) {
        working("writing the skill…", { [skills] in await skills.draft(name: making.name, about: making.about, answers: making.answers) }) { made in
            guard let made else { return self.addError("I couldn't make a skill out of that. Try saying what it should do in a few more words.") }
            self.show(made.skill, made.sample, from: making.from)
        }
    }

    private func show(_ skill: ChatSkill, _ sample: String?, from: Message.ID?) {
        var card = Message(role: .assistant, text: "/\(skill.name): \(skill.instruction)", skill: skill)
        card.madeFrom = from
        card.sample = sample
        messages.append(card)
        onNoted?()
        showExample(on: card.id)
    }

    /// The card's example, answered by the model with the skill on.
    private func showExample(on card: Message.ID) {
        guard let place = messages.firstIndex(where: { $0.id == card }), let skill = messages[place].skill, let sample = messages[place].sample else { return }
        messages[place].example = nil
        Task {
            let reply = await skills.example(of: skill, for: sample)
            // Changed or let go meanwhile: not its example any more.
            guard let place = messages.firstIndex(where: { $0.id == card }), messages[place].skill?.instruction == skill.instruction else { return }
            if let reply, !reply.isEmpty { messages[place].example = reply } else { messages[place].sample = nil }
        }
    }

    /// The card's "change it": said in words, and the card is written again.
    func askForChange(_ card: Message) {
        guard !isBusy else { return }
        ask("What should be different about /\(card.skill?.name ?? "it")?", ["shorter answers", "more detail", "friendlier", "stricter"], Making(changing: card.id))
    }

    private func change(_ card: Message.ID, _ words: String, _ making: Making) {
        guard let old = messages.first(where: { $0.id == card }), let skill = old.skill else { return stopMaking() }
        working("changing it…", { [skills] in await skills.change(skill, words) }) { made in
            guard let made else { return self.addError("I couldn't change it. It's still as it was, above.") }
            // The new card takes the old one's place, and what was said to change it goes.
            guard let from = self.messages.firstIndex(where: { $0.id == making.waiting }) else { return }
            self.messages.removeSubrange(from...)
            self.messages.removeAll { $0.id == card }
            if self.skills.trying?.name == skill.name { self.skills.trying = nil }
            self.show(made.skill.instruction == skill.instruction ? skill.adding(words) : made.skill, made.sample ?? old.sample, from: old.madeFrom)
        }
    }

    /// The card's name and words, edited by hand.
    func edit(_ card: Message, name: String, instruction: String) {
        guard let place = messages.firstIndex(where: { $0.id == card.id }), let old = card.skill else { return }
        let typed = ChatSkill.free(ChatSkill.cleaned(name))
        guard let new = ChatSkill(name: typed.isEmpty ? old.name : typed, instruction: instruction, lasts: old.lasts), new != old else { return }
        if skills.trying?.name == old.name { skills.trying = nil }
        messages[place].skill = new
        messages[place].text = "/\(new.name): \(new.instruction)"
        onNoted?()
        if new.instruction != old.instruction { showExample(on: card.id) }
    }

    /// Busy while the model works; what it made is dropped if another chat is shown by then.
    private func working<Made>(_ words: String, _ work: @escaping () async -> Made, then: @escaping (Made) -> Void) {
        let last = messages.last?.id
        latestMaking = nil
        isBusy = true
        doing = words
        Task {
            let made = await work()
            guard messages.last?.id == last, isBusy else { return }
            doing = nil
            isBusy = false
            then(made)
        }
    }

    /// An answer tapped instead of typed; what's in the field stays there.
    func choose(_ option: String) {
        let typed = draft
        draft = option
        send()
        draft = typed
    }

    /// The card's "try it": its name is in the field, ready for a question.
    func tryOut(_ skill: ChatSkill) {
        skills.trying = skill
        draft = "/\(skill.name) "
        focusRequest += 1
    }

    /// The card's ✕: it goes, with everything said to make it.
    func drop(_ message: Message) {
        guard let place = messages.firstIndex(where: { $0.id == message.id }) else { return }
        if skills.trying?.name == message.skill?.name { skills.trying = nil }
        let first = messages.firstIndex { $0.id == message.madeFrom } ?? place
        messages.removeSubrange(min(first, place)...place)
        onNoted?()
    }

    func addUser(_ text: String, files: [URL] = [], use: ChatSkill.Use? = nil) {
        messages.append(Message(role: .user, text: use?.onLast == true ? "" : text, files: files, tag: use?.typed == true ? use?.name : nil))
    }

    private func releaseWords() {
        guard let text = heldWords else { return }
        heldWords = nil
        if let last = messages.indices.last, messages[last].role == .assistant { messages[last].text = text }
    }

    /// Updates the reply being streamed in, starting a new one if needed.
    func setAssistant(_ text: String) {
        if let last = messages.indices.last, messages[last].role == .assistant, isBusy {
            if holdsWords { heldWords = text } else { messages[last].text = text }
        } else {
            messages.append(Message(role: .assistant, text: text, step: nextStep))
            nextStep = nil
        }
    }

    /// An answer to Socrates or the quiz, marked before they reply; Socrates moves on a step when it's right.
    func mark(_ use: ChatSkill.Use) async -> ChatSkill.Use {
        let socrates = use.name == ChatSkill.anew.name, last = messages.last { $0.step != nil }?.step
        // The last problem's done: this is thanks, or the next one.
        if socrates, last == .done {
            let thanks = NotchChat.isThanks(messages.last?.text ?? "")
            nextStep = thanks ? nil : .understand
            return thanks ? ChatSkill.usual : ChatSkill.anew
        }
        // Only what's been said about this problem; one started "about that" needs what came before too.
        let first = messages.lastIndex { $0.step == .understand && $0.role == .assistant }.map { place in
            var place = place
            while place > 1, messages[place - 2].step == .understand { place -= 2 }
            return place - 1
        }
        let talk = first.flatMap { $0 >= 0 && messages[$0].role == .user && !messages[$0].text.isEmpty ? Array(messages[$0...]) : nil } ?? messages
        let tries = messages.reversed().filter { $0.step != nil }.prefix { $0.step == last }.count
        let marked = await skills.mark(use, in: socrates ? talk : messages, at: last ?? .understand, tries: tries)
        nextStep = marked.step ?? (socrates ? last : nil)
        return marked
    }

    /// Drops a forgotten find from every results card.
    func removeResult(_ id: String) {
        for index in messages.indices { messages[index].results.removeAll { $0.id == id } }
    }

    /// Puts smart search's finds under the latest reply.
    func setResults(_ items: [SmartSearch.Item]) {
        if let last = messages.indices.last(where: { messages[$0].role == .assistant }) { messages[last].results = items }
    }

    func setSources(_ passages: [WebPassage]) {
        guard let last = messages.indices.last, messages[last].role == .assistant else { return }
        var seen = Set<URL>()
        messages[last].sources = Array(passages.filter { seen.insert($0.url).inserted }.prefix(3))
    }

    func offerLookUp() {
        if let last = messages.indices.last, messages[last].role == .assistant { messages[last].offersLookUp = true }
    }

    func offerLook() {
        if let last = messages.indices.last, messages[last].role == .assistant { messages[last].offersLook = true }
    }

    func setWalkthrough(_ steps: PendingWalkthrough) {
        if let last = messages.indices.last(where: { messages[$0].role == .assistant }) { messages[last].walkthrough = steps }
    }

    /// Rewrites the latest reply (a tutorial's checklist ticking along).
    func replaceLastAssistant(_ text: String) {
        if let last = messages.indices.last(where: { messages[$0].role == .assistant }) {
            messages[last].text = text
        } else {
            messages.append(Message(role: .assistant, text: text))
        }
    }

    func addError(_ text: String) {
        messages.append(Message(role: .error, text: text))
    }
}
