import Foundation

/// The sixteen people Deckhand can be (user's ask and pick, 2027-01-02: "all with personalities, all with names",
/// "just these 16 and no others"). Each has a voice made for them (`CrewVoice`), a way of talking for the model
/// (`sheet`) and lines written by hand. Characters of our own: in the manner of some well-known ones, never their
/// names, words or voices.
public struct CrewMember: Sendable, Identifiable, Equatable {
    public let id: String
    public let name: String
    /// Beside the name in Settings.
    public let title: String
    /// Who they are, for the model.
    public let about: String
    let lines: [Crew.Moment: [String]]

    public static func == (a: Self, b: Self) -> Bool { a.id == b.id }

    /// Hush says three words at most: a longer answer is only shown.
    public var mostWords: Int? { id == "hush" ? 3 : nil }
    public func says(_ text: String) -> Bool { mostWords.map { text.split(separator: " ").count <= $0 } ?? true }

    /// What they say after a plain fact, now and then (`DryWit`).
    public var asides: [String] { lines[.aside] ?? [] }
}

public enum Crew {
    /// What was said to them, as far as the handwritten lines go.
    public enum Moment: String, Sendable, CaseIterable {
        case looks, praise, thanks, how, identity, love, missed, insult, joke, bored, hello, bye, sorry, news, taste, aside
    }

    /// Until somebody is picked. `SmallTalk`'s own lines are hers.
    public static let first = "nora"

    public static func member(_ id: String?) -> CrewMember? { members.first { $0.id == id } }

    // MARK: By name

    /// "Magnus, what do you think?": who's meant, and the rest of it. A name that's also a word needs its comma
    /// ("Miles, hello", not "miles to kilometres"); nil when nobody is called.
    public static func addressed(in text: String) -> (member: CrewMember, rest: String)? {
        let said = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let match = said.firstMatch(of: called) else { return nil }
        let name = match.name.lowercased(), rest = said[match.range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
        guard let member = named(name) else { return nil }
        // "Hush!" on its own is being told to be quiet.
        if rest.isEmpty { return member.id == "hush" ? nil : (member, "hello") }
        return (member, rest.prefix(1).uppercased() + rest.dropFirst())
    }

    /// "Switch to Maeve", "let me talk to the professor": who's wanted from now on.
    public static func chosen(in text: String) -> CrewMember? {
        let said = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        guard let match = said.wholeMatch(of: wanted) else { return nil }
        return named(String(match.name))
    }

    /// Asked of somebody by name, a thing only they can answer: what they think, a story, a push. Not about what's on screen.
    public static func isPersonal(_ text: String) -> Bool {
        text.count <= 90 && text.firstMatch(of: personal) != nil && text.firstMatch(of: pointsAway) == nil
    }
    nonisolated(unsafe) private static let personal =
        /^(?:so |and |well )?(?:what (?:do|would) you (?:think|say|reckon|do)|what's your (?:take|advice|opinion)|any (?:thoughts|advice|last words)|tell me (?:something|a story|about yourself)|give me (?:a pep talk|some advice|a push)|cheer me (?:on|up)|say something|wish me luck|talk to me)\b/
        .ignoresCase()
    nonisolated(unsafe) private static let pointsAway = /\b(?:this|that|these|those|here|screen|page|email|code|file|photo|picture|it)\b/.ignoresCase()

    private static func named(_ name: String) -> CrewMember? {
        members.first { member in
            let whole = member.name.lowercased()
            return name == whole || name == whole.split(separator: " ").last.map(String.init)
        }
    }

    nonisolated(unsafe) private static let called =
        /^(?:(?:hey|hi|hello|ok|okay|yo)[, ]+)?(?<name>professor greer|don salvo|sterling|nora|juno|imogen|magnus|vera|maeve|hush|rowan|alder|miles|greer|holmes|salvo|camille|kit)(?:\s*[,.!?:;—-]+\s*|$)/
        .ignoresCase()
    nonisolated(unsafe) private static let wanted =
        /(?:(?:please |can you |could you )?(?:switch|change|swap)(?: your voice| voice| voices| over)? to|(?:can i|could i|let me|i want to|i'd like to) (?:talk|speak) to|(?:get|give|bring) me|put me through to)(?: the)? (?<name>professor greer|don salvo|sterling|nora|juno|imogen|magnus|vera|maeve|hush|rowan|alder|miles|greer|holmes|salvo|camille|kit)(?: please| now)?/

    // MARK: In their own words (the model)

    /// Their instructions for a line of their own. Rules like these in the answer's own prompt did nothing (qwen3.5 stayed
    /// "just a helpful cursor companion"); a short request with examples as earlier turns holds the character (2027-01-02).
    /// `known`: what the user chose to share, only with their switch on.
    public static func sheet(for member: CrewMember, user: String?, known: [String] = []) -> String {
        var text = """
            You are \(member.name), \(member.about) You and the person you're talking to are old friends.

            Reply to their last message only, the way the examples do: one short sentence, or two very short ones, 16 words at \
            most. Plain spoken English that makes sense the first time it's heard, with one dry or surprising turn that belongs to you. \
            Warm underneath.
            Talk about them or yourself, never about computers, screens, cursors, pixels or machines. Don't offer help, don't \
            explain the joke, don't say what they've been doing, don't claim to see or hear anything. No emoji, no quotes or names \
            from films, books or television. Nothing dark, threatening or insulting. If asked, you are an AI.
            """
        if let most = member.mostWords { text += "\nYou never say more than \(most) words." }
        if let user, !user.isEmpty { text += "\nTheir name is \(user); use it rarely." }
        if !known.isEmpty {
            text += "\nThings they've told you (bring one up only if it truly fits what they just said):\n" + known.suffix(8).map { "- \($0)" }.joined(separator: "\n")
        }
        return text
    }

    /// A few exchanges in their manner, other ones each time.
    public static func examples(for member: CrewMember, shuffled: ([Moment]) -> [Moment] = { $0.shuffled() }) -> [ChatTurn] {
        let asked: [Moment: String] = [.thanks: "thanks", .missed: "did you miss me?", .bored: "i'm bored", .insult: "you're useless",
                                       .how: "how are you?", .bye: "goodnight", .news: "guess what, i finished it"]
        return shuffled(asked.keys.sorted { $0.rawValue < $1.rawValue }).prefix(6).flatMap { moment -> [ChatTurn] in
            guard let said = asked[moment], let line = SmallTalk.lines(for: moment, of: member).first else { return [] }
            return [ChatTurn(role: .user, content: said), ChatTurn(role: .assistant, content: line)]
        }
    }

    /// A line from the model that may be said, tidied, or nil: new, short, in character, and claiming nothing it can't know.
    public static func accepted(_ reply: String, from member: CrewMember, used: some Collection<String>) -> String? {
        let line = reply.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"“”")))
        let words = line.split(separator: " ")
        guard !words.isEmpty, words.count <= (member.mostWords ?? 24), !line.contains("\n"), !line.contains("*"),
              !line.unicodeScalars.contains(where: { $0.properties.isEmojiPresentation }),
              line.firstMatch(of: claims) == nil,
              !used.contains(where: { likeness($0, line) > 0.55 }),
              !member.lines.values.joined().contains(where: { likeness($0, line) > 0.55 }) else { return nil }
        return line
    }

    nonisolated(unsafe) private static let claims =
        /\b(?:assistant|language model|cursor companion|how (?:can|may) i (?:help|assist)|here to help|happy to help|i (?:can |could |just )?(?:see|saw|watched|noticed|heard|remember)|i(?:'ve| have) (?:seen|watched|noticed|heard|been watching)|your (?:screen|files?|folders?|desktop|calendar|face|eyes|hair|hands|mother|father|mum|mom|dad|wife|husband|weight|body|bank|salary)|harry|potter|hogwarts|dumbledore|chandler|watson|elementary|corleone|jarvis|ultron|stark|kill|blood|murder|cursor|pixels?|screens?|machine|window|void|delete|die|dead|death|drunk|cut you|you(?:'ve| have) been|sleep now|small hands|ungrateful|pathetic|haunt|dangerous|fool of yourself|only one who matters|absolutely right|brilliant idea|great question|ruin)\b/
        .ignoresCase()

    /// How much of the shorter line's words are in the other, 0…1, small words aside.
    static func likeness(_ a: String, _ b: String) -> Double {
        func words(_ text: String) -> Set<String> {
            Set(text.lowercased().replacing("’", with: "'").split { !$0.isLetter && $0 != "'" }.map(String.init).filter { $0.count > 3 })
        }
        let (x, y) = (words(a), words(b))
        guard min(x.count, y.count) > 1 else { return a.lowercased() == b.lowercased() ? 1 : 0 }
        return Double(x.intersection(y).count) / Double(min(x.count, y.count))
    }
}
