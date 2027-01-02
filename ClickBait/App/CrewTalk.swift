import ClickBaitCore
import Foundation
import Observation

/// What the crew says when it's talked to, and what it has said: no line comes twice while there's another to be had
/// (user's rule, 2027-01-02). First the lines written by hand, then new ones from the model on this Mac.
@MainActor
@Observable
final class CrewTalk {
    /// The tests are hosted in the app, and mustn't write in the user's file.
    static let shared = CrewTalk(file: AppDelegate.isHostingTests ? FileManager.default.temporaryDirectory.appending(path: "crew-\(UUID().uuidString).json")
        : FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appending(path: "ClickBait/crew.json"))

    struct Shared: Codable, Equatable, Identifiable {
        var id = UUID()
        let words: String
        let day: Date
    }
    private struct Kept: Codable {
        /// The crew's own lines, oldest first.
        var used: [String] = []
        /// What the user told them, only with "Let them remember what I tell them" on.
        var shared: [Shared] = []
    }

    private let file: URL
    private var kept: Kept
    var used: [String] { kept.used }
    var shared: [Shared] { kept.shared }

    init(file: URL) {
        self.file = file
        kept = (try? JSONDecoder().decode(Kept.self, from: Data(contentsOf: file))) ?? Kept()
    }

    /// Answered here, with or without the model: not an order and not a how-to.
    static func isTalk(_ text: String) -> Bool { SmallTalk.moment(of: text) != nil || SmallTalk.comfort(for: text) != nil }

    /// A reply when the words are talk, not a question; nil otherwise (the usual answer goes on).
    /// `byName`: they were called ("Magnus, what do you think?"), here or before it got here.
    func reply(to said: String, from picked: CrewMember, byName: Bool = false, user: String?, remembers: Bool, history: [ChatTurn] = [], provider: (any LLMProvider)?) async -> String? {
        let called = Crew.addressed(in: said), member = called?.member ?? picked, text = called?.rest ?? said
        if let line = SmallTalk.comfort(for: text, used: used) { return note(line) }
        let moment = SmallTalk.moment(of: text)
        guard moment != nil || ((byName || called != nil) && Crew.isPersonal(text)) else { return nil }
        defer { if remembers, moment == .news { share(text) } }
        if let line = SmallTalk.reply(to: text, from: member, used: used) { return note(line) }
        if let provider {
            var ask = AskRequest(question: text, screenshotJPEG: Data(), screenshotWidth: 0, screenshotHeight: 0, context: ScreenContext())
            ask.banter = Crew.sheet(for: member, user: user, known: remembers ? shared.map(\.words) : [])
            for _ in 0..<3 {
                ask.history = Crew.examples(for: member) + history.suffix(4)
                guard let said = await AskCoordinator.reply(from: provider, to: ask, within: .seconds(3)), !Task.isCancelled else { break }
                if let line = Crew.accepted(said, from: member, used: used.suffix(300)) {
                    Log.ask.notice("Crew: a new line from the model")
                    return note(line)
                }
            }
        }
        return SmallTalk.reply(to: text, from: member, used: used, again: true).map(note)
    }

    @discardableResult
    func note(_ line: String) -> String {
        kept.used.removeAll { $0 == line }
        kept.used.append(line)
        kept.used = kept.used.suffix(600)
        save()
        return line
    }

    private func share(_ words: String) {
        kept.shared.append(Shared(words: String(words.prefix(120)), day: Date()))
        kept.shared = kept.shared.suffix(40)
        save()
    }

    func forget(_ id: UUID) { kept.shared.removeAll { $0.id == id }; save() }
    func forgetAll() { kept.shared = []; save() }

    private func save() {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        do { try JSONEncoder().encode(kept).write(to: file, options: .atomic) } catch {
            Log.app.error("Crew: couldn't save (\(error.localizedDescription, privacy: .public))")
        }
    }
}
