import ClickBaitCore
import Foundation
import Observation

/// The "/" skills both chats share: Deckhand's five and the user's own, which are kept in a plain file on
/// this Mac. The local model drafts a new one; nothing is kept until they say so.
@MainActor
@Observable
final class SkillStore {
    static let shared = SkillStore()

    private(set) var made: [ChatSkill] = []
    /// A draft being tried out: its name works, but it isn't kept.
    var trying: ChatSkill?
    /// The brain's name (set by the app delegate).
    @ObservationIgnored var brain: () -> String = { "" }
    @ObservationIgnored private let folder: URL
    private var file: URL { folder.appending(path: "skills.json") }

    /// Deckhand's five first, then the user's in the order they made them.
    var all: [ChatSkill] {
        let own = made.filter { $0.name != trying?.name }
        return ChatSkill.builtIn + own + (trying.map { [$0] } ?? [])
    }

    init(folder: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appending(path: "ClickBait")) {
        self.folder = folder
        guard let data = try? Data(contentsOf: file) else { return }
        if let kept = try? JSONDecoder().decode([ChatSkill].self, from: data) {
            made = kept.compactMap { ChatSkill(name: $0.name, instruction: $0.instruction, lasts: $0.lasts) }
        } else {  // unreadable: set aside, not written over
            try? FileManager.default.moveItem(at: file, to: folder.appending(path: "skills-unreadable-\(Int(Date.now.timeIntervalSince1970)).json"))
        }
    }

    func keep(_ skill: ChatSkill) {
        if trying?.name == skill.name { trying = nil }
        if let place = made.firstIndex(where: { $0.name == skill.name }) { made[place] = skill } else { made.append(skill) }
        write()
        Log.app.notice("Skills: kept one (\(self.made.count, privacy: .public) of the user's own)")
    }

    func delete(_ skill: ChatSkill) {
        if trying?.name == skill.name { trying = nil }
        made.removeAll { $0.name == skill.name }
        write()
    }

    private func write() {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(made).write(to: file, options: .atomic)
        } catch {
            Log.app.error("Skills: not saved: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// What to ask before writing it; none when the model can't think of any.
    func questions(about: String) async -> [ChatSkill.Question] {
        ChatSkill.questions(await ask(ChatSkill.questionsPrompt(about: about), schema: ChatSkill.questionsSchema))
    }

    /// The model writes it up, with a message to try it on; the user's own words stand in when it can't.
    func draft(name: String?, about: String, answers: [(question: String, answer: String)] = []) async -> (skill: ChatSkill, sample: String?)? {
        let reply = await ask(ChatSkill.draftPrompt(name: name, about: ChatSkill.brief(about: about, answers: answers)), schema: ChatSkill.draftSchema)
        if reply == nil { Log.app.notice("Skills: the model didn't draft it, using the words as typed") }
        // Without the model, what they answered is kept in their words too.
        let words = ([about] + answers.map { "\($0.question) \($0.answer)." }).joined(separator: ". ")
        return ChatSkill.drafted(reply, name: name, about: reply == nil ? words : about).map { ($0, ChatSkill.sample(reply)) }
    }

    /// The same skill with a change made to it; nil when the model can't.
    func change(_ skill: ChatSkill, _ change: String) async -> (skill: ChatSkill, sample: String?)? {
        guard let reply = await ask(ChatSkill.draftPrompt(name: skill.name, about: change, changing: skill), schema: ChatSkill.draftSchema) else { return nil }
        return ChatSkill.drafted(reply, name: skill.name, about: skill.instruction).map { ($0, ChatSkill.sample(reply)) }
    }

    /// What it really answers with the skill on.
    func example(of skill: ChatSkill, for sample: String) async -> String? {
        await ask(sample + skill.use.rule, system: NotchChat.system)?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// An answer to Socrates or the quiz, marked before they reply; unmarked when the model can't.
    func mark(_ use: ChatSkill.Use, in messages: [ChatModel.Message], at step: ChatSkill.Step, tries: Int) async -> ChatSkill.Use {
        let talk = messages.filter { $0.role != .error && !$0.text.isEmpty }.map { (mine: $0.role == .user, text: $0.text) }
        let check = ChatSkill.check(use, in: talk)
        var reply: String?
        if let check { reply = await ask(check.prompt, schema: check.schema) }
        return ChatSkill.marked(use, by: reply, in: talk, at: step, tries: tries)
    }

    private func ask(_ prompt: String, system: String? = nil, schema: [String: Any]? = nil) async -> String? {
        var call = URLRequest(url: OllamaProvider.baseURL.appending(path: "api/chat"), timeoutInterval: 60)
        call.httpMethod = "POST"
        call.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var body: [String: Any] = [
            "model": brain(), "stream": false, "think": false, "keep_alive": OllamaProvider.keepAlive,
            "messages": (system.map { [["role": "system", "content": $0]] } ?? []) + [["role": "user", "content": prompt]],
            "options": ["temperature": 0, "num_ctx": OllamaProvider.contextTokens, "num_predict": 1200],
        ]
        body["format"] = schema
        call.httpBody = try? JSONSerialization.data(withJSONObject: body, options: .sortedKeys)
        struct Answer: Decodable { struct Message: Decodable { let content: String }; let message: Message }
        let data = try? await URLSession.shared.data(for: call).0
        return data.flatMap { try? JSONDecoder().decode(Answer.self, from: $0) }?.message.content
    }
}
