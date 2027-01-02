import Foundation

/// A way of answering, called by typing "/" and its name in Lookup (user's ask, 2027-01-01). Only words
/// for the model on this Mac: it runs nothing, opens nothing and sends nothing anywhere.
public struct ChatSkill: Codable, Equatable, Identifiable, Sendable {
    /// Small letters and digits, without the "/".
    public let name: String
    /// What it tells the model, as the user would say it.
    public var instruction: String
    /// On for the whole chat, until its pill's ✕; otherwise for the one answer.
    public var lasts: Bool
    public var id: String { name }

    public static let longestName = 20, longestInstruction = 900

    /// Nil when nothing is left of the name or the instruction.
    public init?(name: String, instruction: String, lasts: Bool) {
        let name = Self.cleaned(name), instruction = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !instruction.isEmpty else { return nil }
        (self.name, self.instruction, self.lasts) = (name, String(instruction.prefix(Self.longestInstruction)), lasts)
    }

    private init(_ name: String, lasts: Bool = false, _ instruction: String) {
        (self.name, self.instruction, self.lasts) = (name, instruction, lasts)
    }

    public static func cleaned(_ name: String) -> String {
        String(name.lowercased().unicodeScalars.filter { ("a"..."z").contains($0) || ("0"..."9").contains($0) }.map(Character.init).prefix(longestName))
    }

    public static let builtIn: [ChatSkill] = [
        ChatSkill("likeiam5", """
            Explain it as if I'm five years old: simple, but never wrong. Say what it is, how it works one small step at \
            a time, and why it matters to me. Use short sentences, words a small child knows, and a single comparison to \
            something from a child's day, carried all the way through. Be warm. At most seven sentences, no list.
            """),
        ChatSkill("socrates", lasts: true, """
            Be Socrates: I want to work this out myself, so lead me there with questions. Never state the answer, a \
            result or any step I haven't said myself; when a step needs doing, ask me to do it. Reply in under 45 words. \
            When I'm right, say what exactly was right; when I'm wrong, say kindly that it isn't that, and what to look \
            at again. Then ask one single question, as the last thing: a new one, never one you've asked before.
            """),
        ChatSkill("shorter", """
            Say it in one or two plain sentences. Keep what I'd need to act on or remember: the main point, and any \
            number, condition or warning that would change it. Leave out the rest.
            """),
        ChatSkill("devilsadvocate", """
            Be my devil's advocate: on my side, but hard to convince. Take what I said exactly as I said it. Give the \
            three strongest objections, strongest first, as a numbered list: each one the objection in a short bold \
            sentence, why it matters in one sentence, and one quick way to find out if it's true for me. Use no figures. \
            Then, under "What holds up", one sentence on what is strong in my idea and one on the change that would make \
            it stronger.
            """),
        ChatSkill("quizme", lasts: true, """
            Be my quiz master: kind, but exact. Mark my answer to your last question, teach me the right answer and why \
            in one or two sentences, then ask one single question, as the last thing, without its answer or a hint: \
            always on a new point you haven't asked or just told me, harder if I was right, easier if I wasn't. Ask how \
            and why, not only names.
            """),
    ]

    /// "/createaskill" in the "/" list: what's typed after it is what the new one should do (user's ask, 2027-01-02).
    public static let creating = ChatSkill("createaskill", "makes a new one: say what it should do")

    /// One line for the "/" list.
    public var hint: String {
        switch name {
        case "likeiam5" where self == Self.builtIn[0]: "explains it as if you're five"
        case "socrates" where self == Self.builtIn[1]: "asks you questions until you work it out"
        case "shorter" where self == Self.builtIn[2]: "says it in a sentence or two"
        case "devilsadvocate" where self == Self.builtIn[3]: "argues against what you said"
        case "quizme" where self == Self.builtIn[4]: "asks you one question after another"
        default: instruction
        }
    }

    /// Socrates's way through a problem (user's ask, 2027-01-02: "understand, intuition, brute force, tradeoffs, optimize, final").
    public enum Step: Int, Codable, CaseIterable, Sendable {
        case understand = 1, intuition, bruteForce, tradeoffs, optimize, final, done

        /// Over his bubble, so you know where you are.
        public var label: String {
            switch self {
            case .understand: "1 of 6 · understand"
            case .intuition: "2 of 6 · intuition"
            case .bruteForce: "3 of 6 · brute force"
            case .tradeoffs: "4 of 6 · tradeoffs"
            case .optimize: "5 of 6 · optimize"
            case .final: "6 of 6 · final"
            case .done: "worked out"
            }
        }

        var next: Step { Step(rawValue: rawValue + 1) ?? .done }

        fileprivate func guide(new: Bool) -> String {
            "\n\n(Your one question now is about \(asks).\(new ? "" : " You've asked about that already, so ask it from another side, more concretely.") Stay with the problem I first asked about, don't name this step, and don't hint at what comes after it.)"
        }

        /// What his question is about.
        fileprivate var asks: String {
            switch self {
            case .understand: "what the problem really is: what I'm given, or what a good answer has to do"
            case .intuition: "my gut feeling about this very problem: a guess, no working needed. If it asks for a method, give me a tiny example of it and ask what I'd do by hand"
            case .bruteForce: "the plainest way that would surely get there, however slow or clumsy: what it would do, step by step, or its next step carried out"
            case .tradeoffs: "what's weak about the way I've found: what it costs, where it breaks, or what it leaves unexplained"
            case .optimize: "a better way: what would have to change to mend that weakness. Don't suggest the way yourself, not even as a what if"
            case .final, .done: "the whole answer in my own words from start to finish, tried on one awkward case that you name"
            }
        }
    }

    // MARK: What was typed

    /// A question asked with a skill.
    public struct Use: Equatable, Sendable {
        public let name: String
        /// Goes beside the question: in the system line the local model forgets it.
        public var rule: String
        public let lasts: Bool
        /// "/shorter" on its own: about the last answer, so there's nothing to look at or look up.
        public var onLast = false
        /// Typed with this message, rather than still on from before.
        public var typed = false
        /// It asks one question and waits. Told to, the local model still asked two or three in a row half the
        /// time, so its reply ends at the first (`ended`).
        public var asksOne = false

        /// An answer to its question: marked first (`marked`), so a wrong one isn't called a great start.
        public var checks = false
        /// Where Socrates is with the problem, shown over his reply.
        public var step: Step?
        /// "No idea" to Socrates: he's given a piece to teach first (`marked`).
        var stuck = false
        /// What the chat says while that's worked out.
        public var checking: String { stuck ? "finding a way in…" : "checking your answer…" }

        /// The reply once it has asked its question, or nil while it hasn't.
        public func ended(_ reply: String) -> String? {
            guard asksOne, let asked = reply.firstMatch(of: #/\?["”'’)*_]*(?=\s)/#) else { return nil }
            return String(reply[..<asked.range.upperBound])
        }
    }

    public enum Reading: Equatable, Sendable {
        /// No skill in it: an ordinary message.
        case plain
        case ask(question: String, Use, turnsOn: ChatSkill?)
        /// "/socrates" before anything's been said: on, and waiting.
        case turnOn(ChatSkill)
        /// "/shorter" with nothing to shorten: it stays in the field.
        case wait
        /// "make a skill called /roast that …"; without what it should do, `about` is empty.
        case make(name: String?, about: String)
    }

    /// `on`: the chat's lasting skill. An unknown "/word", or a path like "/Users/…", is an ordinary message.
    public static func read(_ typed: String, among skills: [ChatSkill], on: ChatSkill? = nil, hasAnswer: Bool) -> Reading {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if let request = making(text) { return .make(name: request.name, about: request.about) }
        if text.hasPrefix("/") {
            let parts = text.dropFirst().split(maxSplits: 1, whereSeparator: \.isWhitespace)
            if parts.first?.lowercased() == creating.name {
                let rest = parts.count > 1 ? String(parts[1]) : "", several = rest.split(whereSeparator: \.isWhitespace).count > 1
                // "called /roast that …" is read as it is after "make a skill"; one word alone is its name.
                let request = making("make a skill " + rest) ?? (several ? nil : cleaned(rest), several ? rest : "")
                return .make(name: request.name, about: request.about)
            }
            if let word = parts.first, let skill = skills.first(where: { $0.name == word.lowercased() }) {
                let question = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespacesAndNewlines) : ""
                var use = skill.use(.starting)
                use.typed = true
                if !question.isEmpty { return .ask(question: question, use, turnsOn: skill.lasts ? skill : nil) }
                guard hasAnswer else { return skill.lasts ? .turnOn(skill) : .wait }
                use.onLast = true
                return .ask(question: skill.lasts ? "Start now, with what we've just been talking about."
                                : skill == builtIn[2] ? "Say your last answer again, much shorter, and nothing else."  // "do that with it" came back word for word 2 times in 10
                                : "Do that with your last answer.",
                            use, turnsOn: skill.lasts ? skill : nil)
            }
        }
        guard let on else { return .plain }
        return .ask(question: text, givesUp(text) ? on.released : on.use(stage(of: text, starting: !hasAnswer)), turnsOn: nil)
    }

    /// Socrates and the quiz.
    private var teaches: Bool { lasts && Self.builtIn.contains(self) }

    /// Where I am with Socrates or the quiz. Read here: told "if I'm stuck, …", the local model said "that's fine" to everything.
    enum Stage { case starting, stuck, answering }

    static func stage(of text: String, starting: Bool) -> Stage {
        if starting { return .starting }
        let words = text.lowercased().replacingOccurrences(of: "’", with: "'").split { !$0.isLetter && !$0.isNumber && $0 != "'" }.joined(separator: " ")
        let stuck = ["no idea", "no clue", "not sure", "idk", "dunno", "i don't know", "i dont know", "don't get it", "what do you mean", "i'm stuck", "im stuck", "help"]
        return ["hmm", "um", "pass", "skip", ""].contains(words) || (words.split(separator: " ").count <= 9 && stuck.contains { " \(words) ".contains(" \($0) ") }) ? .stuck : .answering
    }

    /// Said last, where the local model minds it most.
    private func lastCheck(_ stage: Stage) -> String {
        let quiz = name == "quizme"
        let now = switch stage {
        case .starting: quiz ? "I've only named the subject: nothing to mark or teach yet. Just ask the first question."
            : "I've only just asked: nothing to praise or mark yet. Don't say my question back to me: start with a first small question I can answer from what I already know."
        case .stuck: quiz ? "I don't know this one: say kindly that it's fine, teach me its answer, then ask an easier one on a new point."
            : ""  // `helping`
        case .answering: ""
        }
        return now + (quiz ? " Don't give away the answer to the new question."
            : " Leave out every number, result and step that I haven't said myself, and ask me to find the next one.")
    }

    /// "No idea" to Socrates. Only asked an easier question, someone with nothing to go on got nowhere (user,
    /// 2027-01-02: "socrates gets useless tho"), so he teaches: a piece, then an example, then all of it.
    private static func helping(times: Int, piece: String?) -> String {
        let help = switch times {
        case ...1: """
            Teach me one small piece I'm missing\(piece.map { ": \($0)" } ?? ""). Say it in two or three short, plain sentences \
            with an example from everyday life. Leave the final answer for me to find. Then ask one easy question that uses \
            that piece to get one step closer to what I first asked: a new one, never your last question again.
            """
        case 2: """
            Your last explanation didn't help, so don't repeat it. Show me how it goes on a simpler example of the same kind, \
            worked through to its end in two to four short sentences\(piece.map { ". What I'm missing: \($0)" } ?? ""). Then ask one \
            question about my own problem with two choices in it, one of them right.
            """
        default: """
            I've been stuck for a while, so stop leading me: explain all of it from the start, answer included, in at most six \
            short, plain sentences, each following from the one before. Don't sum it up after that. End with exactly this: \
            Now you: how would you say that in your own words?
            """
        }
        return "\n\n(My /socrates skill is on: you teach me by asking, without mentioning the skill. But I don't know this, and another question alone won't help. Don't praise me for not knowing; a kind word is enough. \(help) That question is the last thing you say.)"
    }

    /// How many times in a row I've said I don't know, this one included.
    static func timesStuck(_ talk: [(mine: Bool, text: String)]) -> Int {
        talk.filter(\.mine).dropFirst().reversed().prefix { stage(of: $0.text, starting: false) == .stuck }.count
    }

    // MARK: Marking an answer

    /// What's asked of the model before Socrates or the quiz replies; nil when there's nothing to work out.
    public static func check(_ use: Use, in talk: [(mine: Bool, text: String)]) -> (prompt: String, schema: [String: Any])? {
        guard use.checks else { return nil }
        guard use.stuck else { return (markPrompt(talk), markSchema) }
        guard timesStuck(talk) < 3 else { return nil }
        return ("""
            A teacher leads a learner to an answer by asking questions. The learner has just said they don't know.

            \(shown(talk))

            "final": the true answer to "\(asked(talk))", in a few words.
            "piece": the one small true fact or step the learner is missing to answer the teacher's last question, told to a \
            beginner in one or two short sentences. It must help with what the learner first asked. The next piece only: it \
            must not contain "final".
            """, ["type": "object", "properties": ["final": ["type": "string"], "piece": ["type": "string"]], "required": ["final", "piece"]])
    }

    /// What it's all about. Named outright: left to find it, the marker took "red?" for why the sky is blue.
    private static func asked(_ talk: [(mine: Bool, text: String)]) -> String {
        String((talk.first(where: \.mine)?.text ?? "").prefix(300))
    }

    /// The first message, for what it's all about, and the last eight.
    private static func shown(_ talk: [(mine: Bool, text: String)]) -> String {
        (talk.prefix(max(0, min(1, talk.count - 8))) + talk.suffix(8)).map { ($0.mine ? "Learner: " : "Teacher: ") + $0.text.prefix(600) }.joined(separator: "\n")
    }

    /// The marking is a request of its own. Asked to mark and reply in one go, the local model called "is it 7?"
    /// a great instinct; with the answer worked out in a hidden note first, it told Socrates's pupil the answer.
    static func markPrompt(_ talk: [(mine: Bool, text: String)]) -> String {
        """
        A learner is working something out with a teacher who asks questions. Mark the learner's last message.

        \(shown(talk))

        "answer": work out the true answer to the teacher's last question yourself, in one or two short sentences.
        "goal": the true answer to "\(asked(talk))", in a few words. Not to the teacher's smaller questions on the way.
        "helps": true if what the learner's last message says to do, or works out, is correct and leads towards "goal", even \
        if it isn't what was asked or isn't finished. False for a wrong number or a wrong fact.
        "several": true if "\(asked(talk))" is a problem with more than one good way to do it, some better than others, \
        like writing a program, a design, a plan or a decision. False for a fact, a reason why, or a sum with one answer.
        "solved": true only if the learner's last message itself says "goal", in any words.
        "verdict": how the learner's last message compares with "answer". "right": correct, even if short, unsure, or only a correct next step. "partly \
        right": some of it is correct. "wrong": a wrong fact, a wrong number, or not what was asked. Be strict.
        """
    }

    /// The model fills these in the order they're sent: send with sorted keys, so the answers are worked out before
    /// they're judged. In a dictionary's random order "solved" often came first, and "x is 6" didn't count.
    private static var markSchema: [String: Any] { [
        "type": "object",
        "properties": ["answer": ["type": "string"], "goal": ["type": "string"], "helps": ["type": "boolean"], "several": ["type": "boolean"], "verdict": ["type": "string", "enum": ["right", "partly right", "wrong"]], "solved": ["type": "boolean"]],
        "required": ["answer", "goal", "helps", "several", "solved", "verdict"],
    ] }

    private struct Piece: Decodable { let piece: String }
    private struct Mark: Decodable { let answer: String; let verdict: String; let solved: Bool; var helps: Bool?; var several: Bool? }

    /// Asked with the marking in it. The quiz is told the true answer, to teach it; Socrates only the verdict.
    /// `at`: the step his last question was on, asked about `tries` times now.
    public static func marked(_ use: Use, by reply: String?, in talk: [(mine: Bool, text: String)], at: Step = .understand, tries: Int = 1) -> Use {
        if use.stuck {
            var helped = use
            helped.checks = false
            helped.step = timesStuck(talk) < 3 ? at : .final  // all of it explained: now in their own words
            helped.rule = helping(times: timesStuck(talk), piece: reply.flatMap { try? JSONDecoder().decode(Piece.self, from: Data($0.utf8)) }?.piece)
            return helped
        }
        guard use.checks, let mark = reply.flatMap({ try? JSONDecoder().decode(Mark.self, from: Data($0.utf8)) }) else { return use }
        var marked = use
        marked.checks = false
        let said = switch mark.verdict {
        case "right": "right"
        case "partly right": "only partly right"
        default: "not right"
        }
        let found: String
        if use.name == "quizme" {
            found = "My answer was checked: it's \(said). Start by telling me so. The true answer, to teach me: \(mark.answer)"
        } else if mark.verdict != "wrong", at == .final ? mark.solved || mark.verdict == "right" : mark.solved && mark.several != true {
            marked.step = .done
            found = "My answer was checked: I've said the final answer and it's right. Tell me I've got it, sum up in two sentences how I got there, and ask nothing."
            marked.asksOne = false
        } else if mark.helps == true, mark.verdict != "right" {
            found = "What I said was checked: it's a right step, just not finished. Say what's right about it, then ask me to carry it out."
        } else {
            found = "What I said was checked: it's \(said). Start by telling me so in a few kind words"
                + (mark.verdict == "right" ? ", and say what exactly was right." : "; don't praise it, and point at what to look at again.")
        }
        if use.name == "socrates", marked.step != .done {
            // On when it's right, or after three goes; a whole answer to a problem with better and worse ways goes straight to its weak points.
            let right = mark.verdict == "right" || mark.solved && mark.verdict != "wrong"
            let step = at == .final ? at : right && mark.solved && at.rawValue < Step.tradeoffs.rawValue ? .tradeoffs : right || tries >= 3 ? at.next : at
            marked.step = step
            marked.rule += step.guide(new: step != at)
        }
        marked.rule += "\n\n(\(found))"
        return marked
    }

    /// The first question about a problem; the last one was worked out.
    public static var anew: Use { builtIn[1].use(.starting) }

    public var use: Use { use(.answering) }

    /// With every skill the user made. Left to the drafting, it came back garbled, or made the skill refuse good notes.
    private static let honest = " Use what I've sent and make nothing up. Only if you can't do it at all without something, ask for that in one line."

    func use(_ stage: Stage) -> Use {
        if teaches, name == "socrates", stage == .stuck {
            return Use(name: name, rule: Self.helping(times: 1, piece: nil), lasts: lasts, asksOne: true, checks: true, stuck: true)
        }
        var use = Use(name: name, rule: "\n\n(My /\(name) skill is on. Answer this message that way, without mentioning the skill: \(instruction)\(Self.builtIn.contains(self) ? "" : Self.honest)\(teaches ? "\n" + lastCheck(stage) : ""))", lasts: lasts,
            asksOne: teaches, checks: teaches && stage == .answering)
        if name == "socrates", teaches, stage == .starting {
            use.step = .understand
            use.rule += Step.understand.guide(new: true)
        }
        return use
    }

    /// For a plain question after a skill's answer: the model kept its tone ("Aye matey" about the tides).
    public static let usual = Use(name: "", rule: "\n\n(No skill now. Answer this in your usual plain way, not in the style of earlier answers.)", lasts: false)

    /// "just tell me": this once the answer, whatever the skill holds back.
    private var released: Use {
        Use(name: name, rule: "\n\n(I haven't worked it out and I'm done guessing. Tell me the answer and why, plainly, as if I'd just asked. Ask me nothing.)", lasts: lasts)
    }

    static func givesUp(_ text: String) -> Bool {
        let words = text.lowercased().replacingOccurrences(of: "’", with: "'")
        guard words.split(separator: " ").count <= 10 else { return false }
        return ["just tell me", "just say it", "tell me the answer", "give me the answer", "what's the answer", "what is the answer", "i give up"]
            .contains(where: words.contains)
    }

    /// The ones a "/" and what's typed after it could mean; none once there's a space.
    public static func matching(_ draft: String, among skills: [ChatSkill]) -> [ChatSkill] {
        guard draft.hasPrefix("/"), !draft.contains(where: \.isWhitespace) else { return [] }
        let typed = draft.dropFirst().lowercased()
        return (skills + [creating]).filter { $0.name.hasPrefix(typed) }
    }

    // MARK: Making one

    /// "make a skill called /roast that critiques my writing", "create a /haiku skill that …".
    static func making(_ text: String) -> (name: String?, about: String)? {
        let start = #/^(?:(?:please|can you|could you|hey|now|i want to|i want you to|let's)[ ,]+)*(?:make|create|build|add|write|set up)\s+(?:me\s+)?(?:(?:a|an|another|the|new)\s+)*(?:\/(?<before>\w+)\s+)?skill\b(?<rest>.*)$/#
            .ignoresCase().dotMatchesNewlines()
        guard let found = text.wholeMatch(of: start) else { return nil }
        var rest = String(found.rest).trimmingCharacters(in: .whitespacesAndNewlines), name = found.before.map(String.init)
        // Its name is a "/word", or the word after "called"; without either it must say what it does.
        if let named = rest.prefixMatch(of: #/(?:(?:called|named)\s+)?["“'‘]?\/(?<name>\w+)["”'’]?/#.ignoresCase())
            ?? rest.prefixMatch(of: #/(?:called|named)\s+["“'‘]?(?<name>\w+)["”'’]?/#.ignoresCase()) {
            name = String(named.name)
            rest = String(rest[named.range.upperBound...])
        } else if name == nil, !rest.isEmpty, rest.prefixMatch(of: #/(?:[:,\-–—]|that\b|which\b|who\b|to\b|for\b|where\b|so\b)/#.ignoresCase()) == nil {
            return nil  // "make a skill matrix for my team"
        }
        let about = rest.trimmingCharacters(in: CharacterSet(charactersIn: " ,.:;-–—?").union(.newlines))
        return (name.map(cleaned).flatMap { $0.isEmpty ? nil : $0 }, about.split(separator: " ").count > 1 ? about : "")
    }

    /// Asked before it's written, with answers to tap (user's ask, 2027-01-02: "elaborate, rigorous, but also intuitive").
    public struct Question: Codable, Equatable, Sendable {
        public let question: String
        public let options: [String]
        public init(question: String, options: [String]) { (self.question, self.options) = (question, options) }
    }

    public static var questionsSchema: [String: Any] { [
        "type": "object",
        "properties": ["questions": ["type": "array", "maxItems": 3, "items": [
            "type": "object", "properties": ["question": ["type": "string"], "options": ["type": "array", "minItems": 2, "maxItems": 4, "items": ["type": "string"]]], "required": ["question", "options"],
        ]]],
        "required": ["questions"],
    ] }

    public static func questionsPrompt(about: String) -> String {
        """
        A user is making a skill for their chat assistant: a saved instruction that changes how it answers. They want a \
        skill that does this: \(about)

        Before it's written, ask them the three questions whose answers would change it most. Choose from: what to \
        concentrate on, how the answer is laid out and how long it is, how strict or friendly it is, who it's for, and \
        what it must never do. Make each about this skill in particular, in its own words: for a recipe skill ask what's \
        in the cupboard, not "what should I focus on". Ask how strict it is only if it judges something. Never ask what they've already said, what the \
        skill is called, or what they'd use it on.
        "question": at most twelve plain words, to the user as "you".
        "options": three answers they're likely to give, clearly different from each other, at most five words each. No "other" and no "it depends".
        """
    }

    /// The questions worth asking; none when the model had nothing usable.
    public static func questions(_ reply: String?) -> [Question] {
        struct Reply: Decodable { let questions: [Question] }
        guard let reply, let all = try? JSONDecoder().decode(Reply.self, from: Data(reply.utf8)).questions else { return [] }
        return all.compactMap { asked in
            var seen = Set<String>()
            let options = asked.options.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " .").union(.newlines)) }.filter { !$0.isEmpty && $0.count <= 60 && seen.insert($0.lowercased()).inserted }
            let question = asked.question.trimmingCharacters(in: .whitespacesAndNewlines)
            return question.isEmpty || question.count > 160 || options.count < 2 ? nil : Question(question: question, options: Array(options.prefix(4)))
        }.prefix(3).map { $0 }
    }

    /// Changed in the user's own words, when the model gave it back as it was.
    public func adding(_ words: String) -> ChatSkill {
        var new = self
        new.instruction = String((instruction + " Also: " + words + ".").prefix(Self.longestInstruction))
        return new
    }

    /// What they asked for and how they answered, as the draft is told it.
    public static func brief(about: String, answers: [(question: String, answer: String)]) -> String {
        answers.isEmpty ? about : about + "\n\nAsked about it, they said:\n" + answers.map { "- \($0.question) \($0.answer)" }.joined(separator: "\n")
    }

    public static var draftSchema: [String: Any] { [
        "type": "object",
        "properties": ["name": ["type": "string"], "instruction": ["type": "string"], "kind": ["type": "string", "enum": ["one answer", "whole chat"]], "sample": ["type": "string"]],
        "required": ["name", "instruction", "kind", "sample"],
    ] }

    /// `changing`: one already written, and `about` is what should be different.
    public static func draftPrompt(name: String?, about: String, changing old: ChatSkill? = nil) -> String {
        if let old { return """
            A user has a skill for their chat assistant: a saved instruction that changes how it answers. This is it:

            \(old.instruction)

            They want this changed: \(about)

            "name": \(old.name)
            "instruction": the whole instruction again with that change made, as the user speaking to the assistant. Keep \
            everything the change doesn't touch, take out whatever goes against it, and write the change as something the assistant can \
            do: what it does more of, less of, or never. It can't stay as it is.
            "kind": "\(old.lasts ? "whole chat" : "one answer")", unless the change is about that.
            \(sampleRule)
            """ }
        // Asked for only then: offered to every draft, it made the pirate mark your writing.
        let aboutFeedback = about.contains(#/critique|criti[cz]|feedback|review|coach|teach|tutor|quiz|interview|mistake|correct|mark my|judge|roast/#.ignoresCase())
        let aboutForm = about.contains(#/haiku|limerick|sonnet|poem|rhyme|acrostic/#.ignoresCase())
        return """
        A user wants a skill for their chat assistant: a saved instruction that changes how it answers. Write it.

        What they asked for: a skill that \(name.map { "is called \($0) and " } ?? "")does this: \(about)

        "name": one short word, small letters\(name.map { ": \($0)" } ?? "").
        "instruction": what to tell the assistant, as the user speaking to it ("Critique my writing…"), in \(about.contains("\n") ? "three to six" : "two to four") \
        plain sentences. Keep everything they asked for and make it concrete: the steps or parts of the answer, its \
        length, and what makes it good.\(aboutFeedback ? " Have it say exactly what's wrong and why, what's good, and how to do better." : "")\(aboutForm ? " Name the form (a haiku, a limerick) without describing its rules." : "") Add \
        no subject, fact, tone or extra task they didn't ask for. The user's message comes with it, so don't ask for it.
        "kind": "one answer" when it does something to one message (rewrites, explains, critiques, translates, lists). \
        "whole chat" only when it's a back-and-forth or a role to keep up (interviews me, plays a character, quizzes me, \
        coaches me step by step, always answers in some way).
        \(sampleRule)
        """
    }

    /// Answered for real under the new skill, so they can judge it before keeping it.
    private static let sampleRule = """
        "sample": a message this user might really send with the skill on, one to four sentences. Put in the real details \
        the skill needs: the tasks with their days, the notes with their facts, the question itself. If it works on a \
        text, start with "Here's what I wrote:" and write that text out as an ordinary person would; if it looks for \
        faults, put two real ones of that kind in, like "me and him was late". \
        Nothing famous like the quick brown fox. Never mention the skill, and don't ask for it to be used.
        """

    /// The draft's example message; nil when there isn't a usable one.
    public static func sample(_ reply: String?) -> String? {
        struct Sample: Decodable { let sample: String }
        let text = reply.flatMap { try? JSONDecoder().decode(Sample.self, from: Data($0.utf8)) }?.sample.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.isEmpty ? nil : String(text.prefix(600))
    }

    /// Never the name of one of Deckhand's own.
    public static func free(_ name: String) -> String {
        (builtIn + [creating]).contains { $0.name == name } ? cleaned("my" + name) : name
    }

    private struct Draft: Decodable { let name: String; let instruction: String; let kind: String }

    /// The model's draft, checked; the user's own words when it's no good. Never the name of a built-in one.
    public static func drafted(_ reply: String?, name: String?, about: String) -> ChatSkill? {
        let draft = reply.flatMap { try? JSONDecoder().decode(Draft.self, from: Data($0.utf8)) }
        let words = about.replacing(#/^(?:that|which|who|to|for|where|so)\s+/#.ignoresCase(), with: "")
        let instruction = draft.map(\.instruction).flatMap { $0.split(separator: " ").count >= 3 ? $0 : nil } ?? words
        let fromWords = words.lowercased().split { !$0.isLetter }.first { $0.count > 3 }.map(String.init)
        var chosen = cleaned(name ?? draft?.name ?? "")
        if chosen.isEmpty { chosen = fromWords.map(cleaned) ?? "mine" }
        chosen = free(chosen)
        let keepsOn = words.contains(#/\b(?:only|always|whole chat|one question at a time|until i)\b/#.ignoresCase())
        return ChatSkill(name: chosen, instruction: instruction, lasts: keepsOn || draft?.kind == "whole chat")
    }
}
