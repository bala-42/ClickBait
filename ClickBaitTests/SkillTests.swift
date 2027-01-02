import AppKit
import ClickBaitCore
import Foundation
import SwiftUI
import Testing
@testable import ClickBait

/// The "/" skills in Lookup's chats (`SkillStore`, `ChatModel.send`, `SkillCard`).
@MainActor
struct SkillTests {
    private func folder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "skills-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private func roast() throws -> ChatSkill { try #require(ChatSkill(name: "roast", instruction: "Critique my writing bluntly but fairly. Start with the worst problem, and end with one thing that works.", lasts: false)) }

    @Test func aSkillGoesWithTheQuestionAndStaysOn() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let chat = ChatModel()
        chat.skills = SkillStore(folder: folder)
        var sent: [(String, ChatSkill.Use?)] = []
        chat.onSend = { sent.append(($0, $1)); chat.addUser($0, use: $1) }
        func say(_ text: String) -> Bool { chat.draft = text; return chat.send() }

        #expect(!say("/shorter") && sent.isEmpty && chat.draft == "/shorter ")  // nothing to shorten yet
        #expect(!say("/socrates") && chat.skill?.name == "socrates" && chat.draft.isEmpty && chat.messages.isEmpty)
        #expect(say("why is the sky blue?") && sent.last?.1?.name == "socrates" && chat.messages.last?.tag == nil)
        chat.skill = nil  // its pill's ✕
        #expect(say("and the sea?") && sent.last?.1 == nil)
        chat.setAssistant("It mirrors the sky.")
        #expect(say("/likeiam5") && sent.last?.1?.onLast == true && chat.messages.last?.tag == "likeiam5" && chat.messages.last?.text == "")
        #expect(say("/likeiam5 how does Wi-Fi work?") && sent.last?.0 == "how does Wi-Fi work?" && chat.messages.last?.text == "how does Wi-Fi work?" && chat.skill == nil)
        #expect(say("/Users/me/a.txt what is it") && sent.last?.1 == nil)
        let asked = sent.count
        #expect(say("/createaskill") && sent.count == asked && chat.making != nil && chat.messages.last?.options?.count == 4)
        #expect(say("never mind") && sent.count == asked && chat.making == nil)
        #expect(say("/createaskill roast") && chat.making?.name == "roast")
        #expect(say("/likeiam5 how does Wi-Fi work?") && sent.count == asked + 1 && chat.making == nil)  // asking something else is the way out too
    }

    @Test func oneMadeIsTriedKeptAndDeleted() throws {
        let folder = try folder(), roast = try roast()
        defer { try? FileManager.default.removeItem(at: folder) }
        let chat = ChatModel(), store = SkillStore(folder: folder)
        chat.skills = store
        chat.addUser("make a skill called /roast that critiques my writing")
        let first = chat.messages.last?.id
        chat.messages.append(.init(role: .assistant, text: "How harsh?", options: []))
        chat.addUser("blunt")
        var card = ChatModel.Message(role: .assistant, text: "/roast", skill: roast)
        card.madeFrom = first
        chat.messages.append(card)
        chat.tryOut(roast)
        #expect(chat.draft == "/roast " && store.all.last == roast && SkillStore(folder: folder).made.isEmpty)
        store.keep(roast)
        #expect(store.trying == nil && SkillStore(folder: folder).made == [roast] && store.all.count == 6)
        store.delete(roast)
        #expect(SkillStore(folder: folder).made.isEmpty)
        chat.edit(card, name: "Socrates", instruction: "Critique it kindly.")
        #expect(chat.messages.last?.skill?.name == "mysocrates" && chat.messages.last?.skill?.instruction == "Critique it kindly.")
        chat.askForChange(try #require(chat.messages.last))
        #expect(chat.making?.changing == card.id)
        chat.stopMaking()
        chat.drop(try #require(chat.messages.first { $0.id == card.id }))
        #expect(!chat.messages.contains { $0.skill != nil || $0.role == .user })
        // A file that can't be read is set aside, never written over.
        try Data("not json".utf8).write(to: folder.appending(path: "skills.json"))
        #expect(SkillStore(folder: folder).made.isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).contains { $0.hasPrefix("skills-unreadable") })
    }

    /// Its rule goes beside the newest question only, and a kept chat remembers which skill is on.
    @Test func theRuleGoesBesideTheNewestQuestion() throws {
        let use = ChatSkill.builtIn[1].use
        let turns = [NotchChat.Turn(role: "user", text: "why is the sky blue?", image: nil, use: use), .init(role: "assistant", text: "What colour is sunlight?", image: nil),
                     .init(role: "user", text: "white", image: nil, use: use)]
        let said = NotchChat.messages(turns).compactMap { $0["content"] as? String }
        #expect(said[1] == "why is the sky blue?" && said[3] == "white" + use.rule && !said[0].contains("Socrates"))

        let plain = NotchChat.messages(turns + [.init(role: "assistant", text: "Yes.", image: nil), .init(role: "user", text: "how do tides work?", image: nil)])
        #expect(plain.last?["content"] as? String == "how do tides work?" + ChatSkill.usual.rule + NotchChat.followRule)

        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let chat = NotchChat(folder: folder)
        chat.model.skill = ChatSkill.builtIn[1]
        chat.model.addUser("why is the sky blue?")
        chat.model.setAssistant("What colour is sunlight?")
        chat.startNew()
        #expect(chat.model.skill == nil)  // a new chat starts plain
        let again = NotchChat(folder: folder)
        again.pick(try #require(again.model.chats.first).id)
        #expect(again.model.skill?.name == "socrates" && again.model.messages.count == 2)
    }

    /// Pictures to look at: the "/" list, the pill, and the card, in the notch and the pop-up.
    @Test func theyShow() throws {
        let folder = try folder(), roast = try roast(), pictures = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-notch")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: pictures, withIntermediateDirectories: true)
        let store = SkillStore(folder: folder)
        store.keep(try #require(ChatSkill(name: "haiku", instruction: "Answer in a haiku: three lines of five, seven and five syllables.", lasts: false)))
        func chat(_ draft: String, said: Bool, skill: ChatSkill? = nil) -> ChatModel {
            let chat = ChatModel()
            chat.skills = store
            if said {
                chat.addUser("how does Wi-Fi work?", use: { var use = ChatSkill.builtIn[0].use; use.typed = true; return use }())
                chat.setAssistant("It's like a torch that talks. Your box at home blinks very fast, and your tablet watches the blinks.")
                chat.addUser("make a skill called /roast that critiques my writing bluntly but fairly")
                chat.messages.append(.init(role: .assistant, text: "/roast", skill: roast))
            }
            chat.draft = draft
            chat.skill = skill
            return chat
        }
        let asking = chat("", said: false), written = chat("", said: false)
        asking.draft = "/createaskill"
        asking.send()
        var card = ChatModel.Message(role: .assistant, text: "/roast", skill: roast)
        (card.sample, card.example) = ("I think that our product is very good and people will like it alot.", "**Worst problem:** \"very good\" says nothing. Say what it does better.\n\n**What works:** it's short.")
        written.messages = [card]
        let steps = chat("", said: false, skill: ChatSkill.builtIn[1])
        steps.addUser("check every pair with two loops")
        steps.messages.append(.init(role: .assistant, text: "That finds it every time. What happens to the number of pairs when the list gets ten times longer?", step: .tradeoffs))
        let (notch, _) = try NotchDeckTests().makeNotch()
        for (name, model, tool) in [("list", chat("/", said: true), NotchController.Model.Tool?.some(.main)), ("pill", chat("", said: true, skill: ChatSkill.builtIn[1]), .main),
                                    ("front-list", chat("/", said: false), nil), ("asking", asking, .main), ("steps", steps, .main), ("card", written, .main), ("front-pill", chat("why is the sky blue?", said: false, skill: ChatSkill.builtIn[1]), nil)] {
            let shot = try #require(notch.snapshot(.expanded, tab: .ask, chat: model, tool: tool))
            try shot.representation(using: .png, properties: [:])?.write(to: pictures.appending(path: "skills-\(name).png"))
        }
        // The card on the built-in display, under its camera, and with past chats beside it: a long one of their own explained.
        store.keep(try #require(ChatSkill(name: "interviewer", instruction: "Play the interviewer for the job I name. Ask one question at a time, listen to my answer, then say what was strong, what was missing and how a better answer would start. Never answer for me, and get harder as I get better. After five questions, sum up my two best answers and the one to work on.", lasts: true)))
        for name in ["translator", "proofread", "rubberduck", "headline"] { store.keep(try #require(ChatSkill(name: name, instruction: "Answer as a \(name).", lasts: false))) }
        for (name, draft, chats) in [("socrates", "/s", 0), ("chats", "/", 9), ("long", "/i", 9), ("resting", "", 9)] {
            for notch in [nil, Rect(x: 664, y: 944, width: 184, height: 38)] {
                let (deck, _) = try NotchDeckTests().makeNotch()
                deck.model.notch = notch
                let model = chat(draft, said: false)
                model.chats = (0..<chats).map { .init(id: UUID(), title: "How do tides work \($0 + 1)", last: "The moon pulls the sea towards it.") }
                let shot = try #require(deck.snapshot(.expanded, tab: .ask, chat: model, tool: nil))
                try shot.representation(using: .png, properties: [:])?.write(to: pictures.appending(path: "skills-\(name)-\(notch == nil ? "monitor" : "macbook").png"))
            }
        }
    }

    /// His step is over his bubble and kept with the chat, and a problem that's done makes room for the next.
    @Test func socratesShowsHisStep() async throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let chat = NotchChat(folder: folder), model = chat.model
        model.onSend = { model.addUser($0, use: $1) }
        model.draft = "/socrates how do I sort a list?"
        model.send()
        model.setAssistant("What does sorted mean to you?")
        #expect(model.messages.last?.step == .understand)
        model.onNoted?()
        #expect(NotchChat(folder: folder).model.messages.last?.step == .understand)
        model.messages.append(.init(role: .assistant, text: "You've got it.", step: .done))
        model.addUser("thanks!")
        #expect(await model.mark(ChatSkill.builtIn[1].use) == ChatSkill.usual)
        model.addUser("why is the sky blue?")
        #expect(await model.mark(ChatSkill.builtIn[1].use).step == .understand)
    }

    /// Six steps with the real model (opt-in, as below).
    @Test(.enabled(if: ProcessInfo.processInfo.environment["CLICKBAIT_NOTCH_CHAT"] != nil), arguments: [
        ["/socrates how do I find two numbers in a list that add up to a target?", "I'm given a list of numbers and a target, and I need to return the two that add up to it", "for 2, 7, 11 and target 9 I'd see that 2 and 7 make 9",
         "check every pair with two loops and stop when one adds up", "it's slow: for a long list that's n squared pairs", "remember the numbers I've seen in a dictionary and look up target minus the current one",
         "go through the list once; for each number look up target minus it in the dictionary; if it's there return both, otherwise store it. with 3 and 3 and target 6 it still works because I look before I store"],
        ["/socrates why is the sky blue?", "what makes the sky look blue and not white when sunlight is white", "blue light gets bounced around more by the air", "sunlight is all colours, the air scatters blue most, so blue reaches my eyes from everywhere"],
        ["/socrates what is x if 3x + 4 = 22?", "x is a number and 3 times it plus 4 makes 22", "subtract 4, so 3x is 18", "x is 6"],
    ])
    func sixStepsForReal(lines: [String]) async throws {
        let folder = try folder(), brain = ProcessInfo.processInfo.environment["CLICKBAIT_NOTCH_CHAT"] ?? ""
        defer { try? FileManager.default.removeItem(at: folder) }
        let chat = NotchChat(folder: folder), model = chat.model, store = SkillStore(folder: folder)
        chat.brain = { brain }
        store.brain = { brain }
        model.skills = store
        for line in lines {
            model.draft = line
            #expect(model.send())
            let deadline = Date().addingTimeInterval(60)
            while model.isBusy, Date() < deadline { try await Task.sleep(for: .milliseconds(50)) }
            print("STEPS > \(line)\n  [\(model.messages.last?.step?.label ?? "-")] \(model.messages.last?.text ?? "")")
        }
        let steps = model.messages.compactMap { $0.step?.rawValue }
        #expect(steps.count == lines.count && steps == steps.sorted() && !model.messages.contains { $0.role == .error }, "\(steps)")
    }

    /// The whole way with the real model (opt-in, as below), timed: asked, answered, written, tried out, changed.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["CLICKBAIT_NOTCH_CHAT"] != nil),
          arguments: ["critiques my writing honestly", "help me plan my week", "turn my notes into a clear email"])
    func createdForReal(about: String) async throws {
        let folder = try folder(), brain = ProcessInfo.processInfo.environment["CLICKBAIT_NOTCH_CHAT"] ?? ""
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = ChatModel(), store = SkillStore(folder: folder)
        store.brain = { brain }
        model.skills = store
        func say(_ text: String) async throws {
            let start = Date()
            model.draft = text
            #expect(model.send())
            while model.isBusy, Date().timeIntervalSince(start) < 60 { try await Task.sleep(for: .milliseconds(50)) }
            print("MAKE > \(text)\n  \(model.messages.last?.text ?? "") \(model.messages.last?.options ?? []) (\(String(format: "%.1f", Date().timeIntervalSince(start))) s)")
        }
        func example() async throws {
            let start = Date()
            while model.messages.last?.sample != nil, model.messages.last?.example == nil, Date().timeIntervalSince(start) < 60 { try await Task.sleep(for: .milliseconds(50)) }
            print("MAKE for example: \(model.messages.last?.sample ?? "-")\n  => \(model.messages.last?.example ?? "-") (\(String(format: "%.1f", Date().timeIntervalSince(start))) s)\n")
        }
        try await say("/createaskill")
        try await say(about)
        #expect(model.making != nil)
        for _ in 0..<3 where model.making != nil { try await say(try #require(model.messages.last?.options?.first)) }
        let first = try #require(model.messages.last?.skill)
        try await example()
        #expect(model.messages.last?.example != nil)
        model.askForChange(try #require(model.messages.last))
        try await say("stricter")
        let second = try #require(model.messages.last?.skill)
        #expect(second.instruction != first.instruction && second.name == first.name && model.messages.filter { $0.skill != nil }.count == 1)
        try await example()
    }

    /// Lookup's real code and the real model (opt-in: `TEST_RUNNER_CLICKBAIT_NOTCH_CHAT=<brain>`): made, tried, kept, used.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["CLICKBAIT_NOTCH_CHAT"] != nil))
    func madeAndUsedForReal() async throws {
        let folder = try folder(), brain = ProcessInfo.processInfo.environment["CLICKBAIT_NOTCH_CHAT"] ?? ""
        defer { try? FileManager.default.removeItem(at: folder) }
        let chat = NotchChat(folder: folder), model = chat.model, store = SkillStore(folder: folder)
        chat.brain = { brain }
        store.brain = { brain }
        model.skills = store
        func say(_ text: String) async throws -> ChatModel.Message {
            model.draft = text
            #expect(model.send())
            let deadline = Date().addingTimeInterval(60)
            while model.isBusy, Date() < deadline { try await Task.sleep(for: .milliseconds(100)) }
            let last = try #require(model.messages.last)
            print("LIVE > \(text)\n  \(last.text)\n")
            return last
        }
        var made = try await say("make a skill called /pirate that answers like a pirate in one sentence")
        for _ in 0..<3 where made.skill == nil { made = try await say(try #require(made.options?.first)) }
        let skill = try #require(made.skill)
        #expect(skill.name == "pirate")
        model.tryOut(skill)
        #expect(try await say(model.draft + "what is rain?").role == .assistant)
        store.keep(skill)
        #expect(try await say("how do tides work?").text.range(of: "matey|aye|arr", options: [.regularExpression, .caseInsensitive]) == nil)  // plain again
        #expect(try await say("/shorter").text.count < 340)  // two sentences
        #expect(try await say("/socrates why do we have seasons?").text.filter { $0 == "?" }.count == 1)
        #expect(try await say("the earth gets closer to the sun?").text.contains("?") && model.skill?.name == "socrates")
        #expect(try await say("just tell me").text.localizedCaseInsensitiveContains("tilt"))
        #expect(!model.messages.contains { $0.role == .error })
    }
}

@MainActor
struct ChatScrollTests {
    @Observable final class Words { var heights: [CGFloat] = [900]; var newest = 0 }
    private struct Chat: View {
        let words: Words
        var body: some View {
            ScrollView { VStack(spacing: 0) { ForEach(words.heights.indices, id: \.self) { Color.red.frame(height: words.heights[$0]) } } }
                .followsNewest(words.newest).frame(width: 300, height: 300)
        }
    }

    /// At the end it stays there; scrolled up, a row that grows under the pointer doesn't throw it back down (user's
    /// report, 2027-01-02: "i cannot scroll normally in lookup when i do find"). Something new said does.
    @Test func itStaysWhereYouScrolled() async throws {
        let words = Words(), host = NSHostingView(rootView: Chat(words: words))
        let window = NSWindow(contentRect: CGRect(x: -10_000, y: 0, width: 300, height: 300), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.close() }
        func settle() async throws { try await Task.sleep(for: .milliseconds(250)); host.layoutSubtreeIfNeeded() }
        func find(_ view: NSView) -> NSScrollView? { view as? NSScrollView ?? view.subviews.lazy.compactMap(find).first }
        try await settle()
        let scroll = try #require(find(host))
        var y: CGFloat { scroll.contentView.bounds.minY }
        #expect(abs(y - 600) < 2)
        words.heights.append(100)
        try await settle()
        #expect(abs(y - 700) < 2, "at the end it follows: \(y)")
        scroll.contentView.scroll(to: CGPoint(x: 0, y: 200))
        scroll.reflectScrolledClipView(scroll.contentView)
        try await settle()
        words.heights[1] = 130
        try await settle()
        #expect(abs(y - 200) < 2, "scrolled up it stays: \(y)")
        words.newest = 1
        words.heights.append(50)
        try await settle()
        #expect(abs(y - 780) < 2, "something new is shown: \(y)")
    }

    /// A job's card opens with the whole question in view, and its space above (user's report, 2027-01-02: "scrolled up a bit").
    @Test func aJobsCardOpensWithItsQuestionWhole() async throws {
        let long = String(repeating: "The settings file is missing, so the app has no address to connect to. ", count: 14)
        func entry(_ question: String, chat: [ChatModel.Message]) -> BackgroundJobs.Entry {
            var entry = BackgroundJobs.Entry(job: BackgroundJob(question: question, kind: .answer, homeBundleID: nil, homePID: nil, conversation: Conversation()))
            entry.chatMessages = chat
            return entry
        }
        var done = entry("Why is this red?", chat: [])
        done.job.complete(answer: long, conversation: Conversation())
        let again = entry("How do I make one?", chat: [.init(role: .user, text: "Why is this red?"), .init(role: .assistant, text: long), .init(role: .user, text: "How do I make one?")])
        for (name, entry) in [("done", done), ("asked-again", again)] {
            let card = JobFront(entry: entry, onGo: {}, onRemove: {}, onAsk: { _ in }, onSeen: {}, onEditing: { _ in })
            let host = NSHostingView(rootView: card.frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.gray))
            // The notch opens around it.
            let window = NSWindow(contentRect: CGRect(x: -10_000, y: 0, width: 640, height: 120), styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            window.orderFrontRegardless()
            defer { window.close() }
            for height in stride(from: 120.0, through: 340, by: 20) {
                window.setContentSize(CGSize(width: 640, height: height))
                try await Task.sleep(for: .milliseconds(20))
            }
            try await Task.sleep(for: .milliseconds(400))
            func find(_ view: NSView) -> NSScrollView? { view as? NSScrollView ?? view.subviews.lazy.compactMap(find).first }
            let scroll = try #require(find(host)), y = scroll.contentView.bounds.minY, end = (scroll.documentView?.frame.height ?? 0) - scroll.contentView.bounds.height
            print("JOBCARD \(name) y \(y) end \(end) insets \(scroll.contentInsets)")
            let picture = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: picture)
            try picture.representation(using: .png, properties: [:])?.write(to: FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-notch/job-opens-\(name).png"))
            if name == "done" { #expect(y <= 0, "scrolled up by \(y)") }
        }
    }
}
