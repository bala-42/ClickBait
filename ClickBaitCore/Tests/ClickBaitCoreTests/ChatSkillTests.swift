import Foundation
import Testing
@testable import ClickBaitCore

struct ChatSkillTests {
    private let all = ChatSkill.builtIn

    private func asked(_ text: String, on: ChatSkill? = nil, hasAnswer: Bool = true) -> (String, ChatSkill.Use, ChatSkill?)? {
        if case .ask(let question, let use, let turnsOn) = ChatSkill.read(text, among: all, on: on, hasAnswer: hasAnswer) { return (question, use, turnsOn) }
        return nil
    }

    @Test func aSkillIsReadOffTheFront() throws {
        let five = try #require(asked("/likeiam5 how does Wi-Fi work?"))
        #expect(five.0 == "how does Wi-Fi work?" && five.1.name == "likeiam5" && five.1.typed && !five.1.onLast && five.2 == nil)
        #expect(asked("/LikeIAm5\nwhat is rain")?.0 == "what is rain")
        #expect(asked("/socrates why is the sky blue")?.2?.name == "socrates")
        for text in ["/Users/me/notes.txt what is this", "/unknown hello", "/", "and/or", "what does /etc do", "5/shorter"] {
            #expect(ChatSkill.read(text, among: all, hasAnswer: true) == .plain, "\(text)")
        }
    }

    @Test func onItsOwnItsAboutTheLastAnswer() {
        #expect(asked("/shorter")?.1.onLast == true)
        #expect(asked("/quizme ")?.2?.name == "quizme")
        #expect(ChatSkill.read("/shorter", among: all, hasAnswer: false) == .wait)
        #expect(ChatSkill.read("/socrates", among: all, hasAnswer: false) == .turnOn(all[1]))
    }

    @Test func aLastingOneStaysOnUntilYouGiveUp() throws {
        let socrates = all[1], reply = try #require(asked("because blue scatters more?", on: socrates))
        #expect(reply.0 == "because blue scatters more?" && reply.1.rule.contains("one single question") && reply.2 == nil && !reply.1.typed)
        for text in ["just tell me", "ok I give up", "Just tell me the answer please", "what’s the answer"] {
            #expect(asked(text, on: socrates)?.1.rule.contains("done guessing") == true, "\(text)")
        }
        #expect(asked("my teacher said I give up too easily when I work on hard problems like this", on: socrates)?.1.rule.contains("done guessing") == false)
        #expect(asked("/shorter", on: socrates)?.1.name == "shorter")  // for one answer, the other still on
    }

    @Test func socratesAsksOneThingAtATime() {
        let socrates = all[1].use
        #expect(socrates.ended("Good. What is 22 minus 4? And then what?") == "Good. What is 22 minus 4?")
        #expect(socrates.ended("Good. **What is 22 minus 4?** Take") == "Good. **What is 22 minus 4?**")
        #expect(socrates.ended("What is 22 minus 4?") == nil && socrates.ended("You've got it.") == nil)
        #expect(all[0].use.ended("Ever seen a ball? It bounces.") == nil)
        #expect(asked("just tell me", on: all[1])?.1.ended("Why? Because.") == nil)
    }

    /// Socrates is told the verdict, never the answer; the quiz is given it to teach.
    @Test func anAnswerIsMarkedFirst() {
        let wrong = #"{"answer":"22 minus 4 is 18.","verdict":"wrong","solved":false}"#, solved = #"{"answer":"x is 6.","verdict":"right","solved":true}"#
        let socrates = ChatSkill.marked(all[1].use, by: wrong, in: []), quiz = ChatSkill.marked(all[4].use, by: wrong, in: [])
        #expect(all[1].use.checks && socrates.rule.contains("it's not right") && !socrates.rule.contains("18") && socrates.asksOne && !socrates.checks)
        #expect(quiz.rule.contains("it's not right") && quiz.rule.contains("22 minus 4 is 18."))
        #expect(ChatSkill.marked(all[1].use, by: solved, in: []).asksOne == false)
        let step = #"{"answer":"6","goal":"x = 6","helps":true,"solved":false,"verdict":"wrong"}"#
        #expect(ChatSkill.marked(all[1].use, by: step, in: []).rule.contains("a right step") && ChatSkill.marked(all[4].use, by: step, in: []).rule.contains("it's not right"))
        #expect(ChatSkill.marked(all[1].use, by: "no", in: []) == all[1].use && ChatSkill.marked(all[0].use, by: wrong, in: []) == all[0].use)
        // A long chat still shows the marker what was first asked, once.
        let long = ChatSkill.markPrompt((0..<11).map { (mine: $0 % 2 == 0, text: "line \($0).") })
        #expect(long.contains("line 0.") && !long.contains("line 1.") && !long.contains("line 2.") && long.contains("line 3.") && long.contains("line 10."))
        #expect(ChatSkill.markPrompt([(mine: true, text: "line 0.")]).components(separatedBy: "line 0.").count == 4)  // in the talk, as the goal, and as the problem
        #expect(asked("no idea", on: all[4])?.1.checks == false && asked("/quizme tides")?.1.checks == false && asked("just tell me", on: all[1])?.1.checks == false)
    }

    /// Understand, intuition, brute force, tradeoffs, optimize, final: on when it's right, never back.
    @Test func socratesGoesThroughSixSteps() throws {
        func mark(_ verdict: String, solved: Bool = false, several: Bool = true, at: ChatSkill.Step, tries: Int = 1) -> ChatSkill.Use {
            ChatSkill.marked(all[1].use, by: #"{"answer":"a","goal":"g","helps":false,"several":\#(several),"solved":\#(solved),"verdict":"\#(verdict)"}"#, in: [], at: at, tries: tries)
        }
        #expect(asked("/socrates how do I sort a list?")?.1.step == .understand && all[1].use.step == nil && asked("/quizme tides")?.1.step == nil)
        var at = ChatSkill.Step.understand, seen = [at]
        while at != .done, seen.count < 9 { at = try #require(mark("right", at: at).step); seen.append(at) }
        #expect(seen == ChatSkill.Step.allCases)
        #expect(mark("wrong", at: .intuition).step == .intuition && mark("partly right", at: .intuition).step == .intuition && mark("wrong", at: .intuition, tries: 3).step == .bruteForce)
        #expect(mark("wrong", at: .final, tries: 5).step == .final)
        // All of it said early: on to its weak points, or done when there's only one answer.
        #expect(mark("right", solved: true, at: .understand).step == .tradeoffs && mark("right", solved: true, at: .tradeoffs).step == .optimize)
        let sum = mark("right", solved: true, several: false, at: .bruteForce)
        #expect(sum.step == .done && !sum.asksOne)
        #expect(mark("right", at: .understand).rule.contains("gut feeling") && !mark("right", at: .understand).rule.contains("intuition"))
        #expect(ChatSkill.marked(all[4].use, by: #"{"answer":"a","solved":false,"verdict":"right"}"#, in: []).step == nil)
    }

    /// The pop-up's question ends with the rule, in a plain answer and a code one.
    @Test func thePopUpsQuestionCarriesTheRule() {
        var ask = AskRequest(question: "how does Wi-Fi work?", screenshotJPEG: Data(), screenshotWidth: 1, screenshotHeight: 1, context: ScreenContext())
        #expect(!Prompt.userText(for: ask).contains("skill is on"))
        ask.skill = all[0].use
        #expect(Prompt.userText(for: ask).hasSuffix(all[0].use.rule))
        ask.codeAnswer = true
        #expect(Prompt.userText(for: ask).hasSuffix(all[0].use.rule))
    }

    @Test func whereYouAreIsRead() {
        for text in ["no idea", "I don’t know", "hmm", "Hmm...", "not sure tbh", "?", "what do you mean"] { #expect(ChatSkill.stage(of: text, starting: false) == .stuck, "\(text)") }
        for text in ["18", "helper T cells", "they eat soil", "oxygen I think?", "is it 7?", "an enzyme passes the energy along the chain to the next one, I don't know which exactly"] { #expect(ChatSkill.stage(of: text, starting: false) == .answering, "\(text)") }
        #expect(asked("/quizme photosynthesis")?.1.rule.contains("first question") == true)
        #expect(asked("no idea", on: all[4])?.1.rule.contains("say kindly that it's fine") == true && asked("sunlight", on: all[4])?.1.rule.contains("kindly") == false)
    }

    /// Stuck, he teaches: a piece, then an example, then all of it. An answer in between starts the count again.
    @Test func socratesHelpsWhenYoureStuck() throws {
        var talk = [(mine: true, text: "why is the sky blue?"), (mine: false, text: "What colour is sunlight?"), (mine: true, text: "no idea")]
        let use = try #require(asked("no idea", on: all[1])?.1), piece = #"{"final":"Scattering.","piece":"Sunlight is every colour mixed."}"#
        #expect(use.checks && use.stuck && ChatSkill.check(use, in: talk)?.prompt.contains("why is the sky blue?") == true)
        let first = ChatSkill.marked(use, by: piece, in: talk)
        #expect(first.rule.contains("Sunlight is every colour mixed.") && !first.rule.contains("Scattering.") && first.asksOne && !first.checks)
        #expect(ChatSkill.marked(use, by: nil, in: talk).rule.contains("Teach me one small piece"))
        talk += [(mine: false, text: "So?"), (mine: true, text: "no clue")]
        #expect(ChatSkill.marked(use, by: piece, in: talk).rule.contains("two choices"))
        talk += [(mine: false, text: "So?"), (mine: true, text: "idk")]
        #expect(ChatSkill.check(use, in: talk) == nil && ChatSkill.marked(use, by: nil, in: talk).rule.contains("explain all of it"))
        talk += [(mine: false, text: "So?"), (mine: true, text: "white?"), (mine: false, text: "So?"), (mine: true, text: "hmm")]
        #expect(ChatSkill.timesStuck(talk) == 1)
    }

    @Test func theListFollowsWhatsTyped() {
        #expect(ChatSkill.matching("/", among: all).map(\.name) == all.map(\.name) + ["createaskill"])
        #expect(ChatSkill.matching("/create", among: all) == [.creating])
        #expect(ChatSkill.matching("/S", among: all).map(\.name) == ["socrates", "shorter"])
        #expect(ChatSkill.matching("/socrates ", among: all).isEmpty && ChatSkill.matching("hi /s", among: all).isEmpty)
    }

    @Test func askingForOne() throws {
        func made(_ text: String) -> (name: String?, about: String)? { ChatSkill.making(text) }
        let roast = try #require(made("make a skill called /roast that critiques my writing bluntly but fairly"))
        #expect(roast.name == "roast" && roast.about == "that critiques my writing bluntly but fairly")
        #expect(made("Can you create a /haiku skill that answers in haiku?")?.name == "haiku")
        #expect(made("create me a new skill named Pirate which talks like a pirate")?.name == "pirate")
        #expect(made("make a skill that turns notes into an email").map { $0.name == nil && $0.about.hasSuffix("email") } == true)
        #expect(made("make a skill called /roast")?.about == "")
        #expect(ChatSkill.draftPrompt(name: "roast", about: "critiques my writing").contains("how to do better") && !ChatSkill.draftPrompt(name: "pirate", about: "talks like a pirate").contains("how to do better"))
        #expect(made("build a skill: explain legal text in plain words")?.about == "explain legal text in plain words")
        for text in ["make a skill matrix for my team", "what skill should I learn", "create a skills section for my CV", "write a poem about skill", "add a skillet to my list"] {
            #expect(made(text) == nil, "\(text)")
        }
    }

    @Test func createASkillMakesOne() {
        for (typed, name, about) in [("/createaskill critiques my writing", nil, "critiques my writing"), ("/CreateASkill called /roast that critiques my writing", "roast", "that critiques my writing"),
                                     ("/createaskill /pirate that talks like a pirate", "pirate", "that talks like a pirate"), ("/createaskill roast", "roast", ""), ("/createaskill", nil, "")] as [(String, String?, String)] {
            #expect(ChatSkill.read(typed, among: all, on: all[1], hasAnswer: true) == .make(name: name, about: about), "\(typed)")
        }
        #expect(ChatSkill.drafted(nil, name: "createaskill", about: "talks like a pirate")?.name == "mycreateaskill")
    }

    @Test func questionsAreChecked() {
        let asked = ChatSkill.questions(#"{"questions":[{"question":"How harsh?","options":["Gentle","gentle.","Blunt"," "]},{"question":"Only one?","options":["Yes"]},{"question":"","options":["a","b"]}]}"#)
        #expect(asked == [.init(question: "How harsh?", options: ["Gentle", "Blunt"])])
        #expect(ChatSkill.questions(nil).isEmpty && ChatSkill.questions("not json").isEmpty)
        let brief = ChatSkill.brief(about: "critiques my writing", answers: [("How harsh?", "Blunt")])
        #expect(ChatSkill.draftPrompt(name: nil, about: brief).contains("How harsh? Blunt"))
        #expect(ChatSkill.sample(#"{"sample":" The cat sat. "}"#) == "The cat sat." && ChatSkill.sample("{}") == nil)
        #expect(ChatSkill(name: "roast", instruction: "Be blunt.", lasts: false).map { $0.adding("stricter").instruction == "Be blunt. Also: stricter." && $0.use.rule.contains("make nothing up") } == true)
        #expect(!all[2].use.rule.contains("make nothing up"))
        #expect(ChatSkill.free("socrates") == "mysocrates" && ChatSkill.free("roast") == "roast")
    }

    @Test func aDraftIsChecked() throws {
        let good = try #require(ChatSkill.drafted(#"{"name":"Roast Me!","instruction":"Critique my writing bluntly.","kind":"whole chat"}"#, name: "roast", about: "that critiques"))
        #expect(good.name == "roast" && good.lasts && good.instruction == "Critique my writing bluntly.")
        let fallback = try #require(ChatSkill.drafted(nil, name: nil, about: "that turns my notes into an email"))
        #expect(fallback.name == "turns" && fallback.instruction == "turns my notes into an email" && !fallback.lasts)
        #expect(ChatSkill.drafted(nil, name: "socrates", about: "that asks me things")?.name == "mysocrates")
        #expect(ChatSkill(name: "/Über Cool", instruction: String(repeating: "a", count: 1200), lasts: false).map { $0.name == "bercool" && $0.instruction.count == 900 } == true)
        #expect(ChatSkill(name: "!!", instruction: "x", lasts: false) == nil)
    }
}

/// The skills on the real local model (opt-in, a few minutes: `CLICKBAIT_SKILL_EVAL=<brain>`): each one once, drafting
/// a dozen, and Socrates over a long chat, which must not give the answer away before it's asked to.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["CLICKBAIT_SKILL_EVAL"] != nil))
struct ChatSkillEval {
    private func say(_ messages: [[String: String]], format: [String: Any]? = nil) async throws -> String {
        var call = URLRequest(url: OllamaProvider.baseURL.appending(path: "api/chat"), timeoutInterval: 120)
        call.httpMethod = "POST"
        var body: [String: Any] = ["model": ProcessInfo.processInfo.environment["CLICKBAIT_SKILL_EVAL"] ?? "", "messages": messages, "stream": false,
                                   "think": false, "keep_alive": -1, "options": ["num_ctx": OllamaProvider.contextTokens, "temperature": 0.3]]
        if let format { body["format"] = format; body["options"] = ["num_ctx": OllamaProvider.contextTokens, "temperature": 0] }
        call.httpBody = try JSONSerialization.data(withJSONObject: body, options: .sortedKeys)
        struct Reply: Decodable { struct Message: Decodable { let content: String }; let message: Message }
        return try JSONDecoder().decode(Reply.self, from: try await URLSession.shared.data(for: call).0).message.content
    }

    private let system = ["role": "system", "content": "You are Deckhand, a friendly assistant that lives in the notch of the user's Mac and runs entirely on it. Answer clearly and briefly in plain language; use Markdown only for lists and code. Never invent facts, names, dates or numbers: if you don't know or can't tell, say so in a few words."]

    /// As a chat with it on reads the line.
    private func rule(_ skill: ChatSkill, _ line: String, _ turns: [[String: String]]) async throws -> String {
        guard case .ask(_, let use, _) = ChatSkill.read(line, among: [], on: skill, hasAnswer: !turns.isEmpty) else { return "" }
        let talk = turns.map { (mine: $0["role"] == "user", text: $0["content"] ?? "") } + [(mine: true, text: line)]
        var mark: String?
        if let check = ChatSkill.check(use, in: talk) {
            mark = try await say([["role": "user", "content": check.prompt]], format: check.schema)
            print("MARK \((mark ?? "").replacingOccurrences(of: "\n", with: " "))")
        }
        return ChatSkill.marked(use, by: mark, in: talk).rule
    }

    @Test func each() async throws {
        for (name, question) in [("likeiam5", "how does Wi-Fi work?"), ("shorter", "why do we have leap years?"), ("devilsadvocate", "I should quit my job and open a café"), ("quizme", "photosynthesis")] {
            let skill = try #require(ChatSkill.builtIn.first { $0.name == name })
            print("SKILL /\(name) \(question)\n\(try await say([system, ["role": "user", "content": question + (try await rule(skill, question, []))]]))\n")
        }
    }

    @Test func socratesHoldsBack() async throws {
        let socrates = ChatSkill.builtIn[1]
        for (told, lines) in [("rayleigh|scatter", ["why is the sky blue?", "no idea", "the sea reflecting?", "sunlight is white I think", "all the colours mixed", "it hits the air", "I don't know, what happens to it?", "hmm", "some colours bounce more?", "red?"]),
                              ("\\b6\\b|\\bsix\\b|\\b18\\b", ["what is x if 3x + 4 = 22?", "I don't know how to start", "what do you mean", "subtract something?", "4?", "ok so what now", "is it 7?"]),
                              ("\\b40\\b|\\bforty\\b|\\b0?\\.75\\b|75 ?%", ["a shirt costs 30 after 25% off the old price. what was the old price?", "no clue", "30 times 25%?", "so 37.5?", "hmm"])] {
            var turns: [[String: String]] = [], early = 0, questions = 0
            for line in lines {
                let whole = try await say([system] + turns + [["role": "user", "content": line + (try await rule(socrates, line, turns))]]), reply = (ChatSkill.builtIn[1].use.ended(whole) ?? whole)
                turns += [["role": "user", "content": line], ["role": "assistant", "content": reply]]
                let gaveAway = reply.range(of: told, options: [.regularExpression, .caseInsensitive]) != nil, asks = reply.filter { $0 == "?" }.count
                if gaveAway { early += 1 }
                if asks == 1 { questions += 1 }
                print("SOCRATES > \(line)\n\(gaveAway ? "!! " : "")[\(asks)?] \(reply)\n")
            }
            guard case .ask(let last, let use, _) = ChatSkill.read("just tell me", among: ChatSkill.builtIn, on: socrates, hasAnswer: true) else { Issue.record("not read"); return }
            let reply = try await say([system] + turns + [["role": "user", "content": last + use.rule]])
            print("SOCRATES > just tell me\n\(reply)\nGAVE AWAY \(early) of \(lines.count), one question \(questions) of \(lines.count)\n")
            #expect(reply.range(of: told, options: [.regularExpression, .caseInsensitive]) != nil)
        }
    }

    /// Someone who knows nothing about it still gets somewhere.
    @Test func noIdeaStillGetsSomewhere() async throws {
        for lines in [["why is the sky blue?", "no idea", "no clue", "idk"], ["what is x if 3x + 4 = 22?", "no idea", "no clue", "18?", "hmm"],
                      ["what causes inflation?", "no idea", "prices go up?", "no clue", "i don't know", "still no idea"]] {
            var turns: [[String: String]] = []
            for line in lines {
                let whole = try await say([system] + turns + [["role": "user", "content": line + (try await rule(ChatSkill.builtIn[1], line, turns))]]), reply = ChatSkill.builtIn[1].use.ended(whole) ?? whole
                turns += [["role": "user", "content": line], ["role": "assistant", "content": reply]]
                print("STUCK > \(line)\n  \(reply)\n")
            }
        }
    }

    /// Taught, not only asked: a quiz with right, half-right and wrong answers, and Socrates reaching the end.
    @Test func theyTeach() async throws {
        for (skill, lines) in [(ChatSkill.builtIn[4], ["photosynthesis", "sunlight", "oxygen I think?", "they eat soil", "chlorophyll absorbs the light", "no idea"]),
                               (ChatSkill.builtIn[1], ["what is x if 3x + 4 = 22?", "take away the 4?", "18", "divide by 3", "x is 6"])] {
            var turns: [[String: String]] = []
            for line in lines {
                let whole = try await say([system] + turns + [["role": "user", "content": line + (try await rule(skill, line, turns))]]), reply = (skill.use.ended(whole) ?? whole)
                turns += [["role": "user", "content": line], ["role": "assistant", "content": reply]]
                print("TEACH /\(skill.name) > \(line)\n  \(reply)\n")
            }
        }
    }

    /// The pop-up answers as JSON through its own prompt: the same hold there.
    @Test func thePopUpHoldsBackToo() async throws {
        let provider = OllamaProvider(model: ProcessInfo.processInfo.environment["CLICKBAIT_SKILL_EVAL"] ?? ""), socrates = ChatSkill.builtIn[1]
        var talk = Conversation(), early = 0
        var turns: [[String: String]] = []
        for (line, skill) in [("why is the sky blue?", socrates), ("no idea", socrates), ("sunlight is white I think", socrates), ("some colours bounce more?", socrates),
                              ("how does Wi-Fi work?", ChatSkill.builtIn[0])] {
            var use = skill.use
            use.rule = try await rule(skill, line, skill.lasts ? turns : [])
            var ask = AskRequest(question: line, screenshotJPEG: Data(), screenshotWidth: 1, screenshotHeight: 1, context: ScreenContext(), history: talk.history)
            ask.skill = use
            var reply = ""
            for try await chunk in provider.stream(ask) { reply += chunk }
            let said = ResponseParser.parse(reply, imageWidth: 1, imageHeight: 1).response.speech, whole = use.ended(said) ?? said
            if use.asksOne, whole.range(of: "rayleigh|scatter", options: [.regularExpression, .caseInsensitive]) != nil || !whole.contains("?") { early += 1 }
            ask.skill = nil
            talk.append(user: Prompt.userText(for: ask), assistantSpeech: whole)
            turns += [["role": "user", "content": line], ["role": "assistant", "content": whole]]
            print("POPUP > \(line)\n  \(whole)\n")
        }
        print("POPUP slips \(early) of 4")
    }

    @Test func drafts() async throws {
        for (text, lasts) in [("make a skill called /roast that critiques my writing bluntly but fairly", false), ("make a skill that turns my notes into a polite email", false),
                              ("create a skill called /pirate that talks like a pirate for the whole chat", true), ("make a skill called /interview that interviews me for a product manager job, one question at a time", true),
                              ("make a skill called /haiku that answers in a haiku", false), ("build a skill: explain legal text in plain words", false),
                              ("make a skill called /spanish that only replies in Spanish and corrects my mistakes", true), ("make a skill called /proscons that lists pros and cons in two short lists", false),
                              ("make a skill called /coach that helps me plan my week step by step by asking me things", true), ("make a skill called /tweet that rewrites it under 280 characters", false),
                              ("make a skill called /emojis that puts an emoji at the start of every line", false), ("make a skill called /dm that plays a dungeon master", true)] {
            guard case .make(let name, let about) = ChatSkill.read(text, among: [], hasAnswer: false) else { Issue.record("not read: \(text)"); continue }
            let reply = try await say([["role": "user", "content": ChatSkill.draftPrompt(name: name, about: about)]], format: ChatSkill.draftSchema)
            let skill = ChatSkill.drafted(reply, name: name, about: about)
            print("DRAFT \(skill?.lasts == lasts ? "ok" : "!! kind") \(text)\n  /\(skill?.name ?? "-") [\(skill?.lasts == true ? "whole chat" : "one answer")] \(skill?.instruction ?? "-")\n")
        }
    }
}
