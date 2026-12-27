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
    var isBusy = false
    /// The chat is shrinking away (then its window closes).
    var isClosing = false
    /// Tucked into the companion while an answer is on its way (the panel is hidden but
    /// keeps its place); it grows back out when the answer starts arriving.
    var isTucked = false
    /// Where the companion is, as a point in the card (0…1 each way): the card grows out
    /// of it on opening and shrinks back into it on closing.
    var companionAnchor = UnitPoint.topLeading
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

    @ObservationIgnored var onSend: ((String) -> Void)?
    /// The notch's chat: its New chat (set) and eye button (`offersLook`); the eye on means a
    /// screenshot goes with the next message.
    @ObservationIgnored var onClear: (() -> Void)?
    /// Lookup's kept chats, the latest first, and the one shown (it's among them once answered).
    struct Kept: Identifiable, Equatable { let id: UUID; let title: String; var last = "" }
    var chats: [Kept] = []
    var chat: UUID?
    /// Lookup's column: the kept chats, and the one shown before its first answer too.
    var chatList: [Kept] {
        guard let chat, !messages.isEmpty, !chats.contains(where: { $0.id == chat }) else { return chats }
        return [Kept(id: chat, title: messages.first { $0.role == .user }?.text ?? "Chat", last: isBusy ? "Thinking…" : messages.last?.text ?? "")] + chats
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

    func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isBusy else { return }
        draft = ""
        onSend?(text)
    }

    func addUser(_ text: String, files: [URL] = []) {
        messages.append(Message(role: .user, text: text, files: files))
    }

    /// Updates the reply being streamed in, starting a new one if needed.
    func setAssistant(_ text: String) {
        if let last = messages.indices.last, messages[last].role == .assistant, isBusy {
            messages[last].text = text
        } else {
            messages.append(Message(role: .assistant, text: text))
        }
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
