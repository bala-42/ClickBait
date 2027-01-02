import AppKit
import AVFoundation
import ClickBaitCore
import Foundation
import Testing
@testable import ClickBait

/// The notch's own chat against the real local model (opt-in: `TEST_RUNNER_CLICKBAIT_NOTCH_CHAT=<brain>`):
/// it answers, and a follow-up remembers the turn before.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["CLICKBAIT_NOTCH_CHAT"] != nil))
struct NotchChatTests {
    @Test func remembersItsOwnTurns() async throws {
        let chat = NotchChat(folder: try temporaryFolder())
        chat.brain = { ProcessInfo.processInfo.environment["CLICKBAIT_NOTCH_CHAT"] ?? "" }
        func ask(_ text: String) async throws -> String {
            chat.send(text)
            let deadline = Date().addingTimeInterval(90)
            while chat.model.isBusy, Date() < deadline { try await Task.sleep(for: .milliseconds(200)) }
            return chat.model.messages.last?.text ?? ""
        }
        let first = try await ask("My cat is called Biscuit. Say hello to her in one short sentence.")
        let second = try await ask("What is my cat called? Answer with just the name.")
        print("NOTCH first: \(first)\nNOTCH second: \(second)")
        #expect(second.localizedCaseInsensitiveContains("biscuit"))
        chat.startNew()
        #expect(chat.model.messages.isEmpty)
    }

    @Test func writesThenReadsAloud() async throws {
        let chat = NotchChat(folder: try temporaryFolder())
        chat.brain = { ProcessInfo.processInfo.environment["CLICKBAIT_NOTCH_CHAT"] ?? "" }
        var heard = ""
        chat.read = { heard = $0; return ReadAloud.reading }
        chat.send("write a four-line poem about rain and read it aloud")
        let deadline = Date().addingTimeInterval(90)
        while chat.model.isBusy || heard.isEmpty, Date() < deadline { try await Task.sleep(for: .milliseconds(200)) }
        print("NOTCH read aloud: \(heard)")
        #expect(heard.localizedCaseInsensitiveContains("rain") && !heard.localizedCaseInsensitiveContains("accessibility") && !heard.contains("can't read"))
    }

    @Test func searchesThisMac() async throws {
        let chat = NotchChat(folder: try temporaryFolder())
        chat.brain = { ProcessInfo.processInfo.environment["CLICKBAIT_NOTCH_CHAT"] ?? "" }
        let settings = AppSettings()
        chat.searchSettings = { (settings.notchNote, settings.visionOptions, nil) }
        chat.send("find shampoo videos")
        let deadline = Date().addingTimeInterval(90)
        while chat.model.isBusy, Date() < deadline { try await Task.sleep(for: .milliseconds(200)) }
        let reply = chat.model.messages.last
        print("NOTCH search: \(reply?.text ?? "-") [\(reply?.results.count ?? 0) results]")
        #expect((reply?.results.count ?? 0) > 0)
    }
}

/// Lookup on questions with known answers, through its real code (opt-in, about a minute; online with
/// `CLICKBAIT_LOOKUP_EVAL=web`, else local): how many are right, and what it offers when it doesn't know.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["CLICKBAIT_LOOKUP_EVAL"] != nil))
struct LookupEvalTests {
    @Test func facts() async throws {
        let online = ProcessInfo.processInfo.environment["CLICKBAIT_LOOKUP_EVAL"] == "web"
        let settings = AppSettings(), internet = InternetMode()
        if online { internet.toggle() }
        let questions = [("Who painted The Ambassadors in 1533?", "holbein"), ("What year was the Merlion statue unveiled in Singapore?", "1972"),
                         ("What is the capital of Burkina Faso?", "ouagadougou"), ("Who wrote the novel The God of Small Things?", "roy"),
                         ("Which element has atomic number 74?", "tungsten"), ("Who won the 1992 Booker Prize?", "ondaatje|unsworth"),
                         ("What year did George Town, Penang become a UNESCO World Heritage Site?", "2008"), ("Who directed In the Mood for Love?", "wong kar"),
                         ("How tall is Mount Kinabalu in metres?", "4[, ]?095"), ("Who was the first President of Singapore?", "yusof"),
                         ("Which architect designed Marina Bay Sands?", "safdie"), ("Who composed the opera Akhnaten?", "glass"),
                         ("what is the motto of usaf pararescue", "others may live"), ("Who won the 1987 Balestier Chess Cup?", "not|n't|no "), ("What is the latest version of Swift?", "[67]\\.\\d"),
                         ("Will it rain in Singapore tomorrow?", "%|likely|yes"), ("How much is 100 US dollars in Singapore dollars?", "12\\d|13\\d"), ("What does petrichor mean?", "rain")]
        var right = 0
        for (question, wanted) in questions {
            let folder = try temporaryFolder()
            defer { try? FileManager.default.removeItem(at: folder) }
            let chat = NotchChat(folder: folder), start = Date()
            chat.brain = { Brain.standard.model }
            chat.model.internet = internet
            chat.lookUp = { await AskCoordinator.lookUp(question: $0, earlier: $1, reason: $2, provider: settings.makeProvider(), settings: settings) }
            chat.send(question)
            while chat.model.isBusy, Date().timeIntervalSince(start) < 60 { try await Task.sleep(for: .milliseconds(50)) }
            let last = chat.model.messages.last, answer = last?.text ?? ""
            let good = answer.range(of: wanted, options: [.regularExpression, .caseInsensitive]) != nil
            right += good ? 1 : 0
            print("EVAL \(good ? "ok" : "NO") \(String(format: "%.1f", Date().timeIntervalSince(start)))s offer=\(last?.offersLookUp ?? false) \(question.prefix(40)) | \(answer.replacingOccurrences(of: "\n", with: " ").prefix(330))")
        }
        print("EVAL == \(online ? "web" : "local") \(right)/\(questions.count)")
    }
}

/// Never the user's own chats.
private func temporaryFolder() throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appending(path: "NotchChats-\(UUID())")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
}

@MainActor
struct NotchChatsTests {
    private static let old = #"{"messages":[{"role":"user","text":"what's a monad?","results":[]},{"role":"assistant","text":"A pattern.","results":[]}],"turns":[{"role":"user","text":"what's a monad?"},{"role":"assistant","text":"A pattern."}]}"#

    @Test func severalChatsAreKeptPickedAndDeleted() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let single = folder.appending(path: "lookup-chat.json")
        try Self.old.write(to: single, atomically: true, encoding: .utf8)
        // The one chat from before is the first of them.
        let chat = NotchChat(folder: folder), model = chat.model
        #expect(model.messages.count == 2 && model.chats.map(\.title) == ["what's a monad?"])
        let first = try #require(model.chat)
        chat.startNew()
        #expect(model.messages.isEmpty && model.chats.count == 1 && model.chat != first)
        #expect(!FileManager.default.fileExists(atPath: single.path))
        model.addUser("plan a week in Lisbon")
        model.setAssistant("Day one: Alfama.")
        let second = try #require(model.chat)
        #expect(model.chatList.map(\.id) == [second, first])  // there before its answer is kept
        chat.pick(first)
        #expect(model.messages.map(\.text) == ["what's a monad?", "A pattern."] && model.chats.count == 2)
        chat.pick(second)
        #expect(model.messages.last?.text == "Day one: Alfama.")
        chat.rename(first, to: "  Monads ")
        #expect(NotchChat(folder: folder).model.chats.contains { $0.title == "Monads" })
        chat.pick(first)
        chat.pick(second)
        #expect(model.chats.contains { $0.title == "Monads" })  // its name outlives another look
        chat.rename(first, to: " ")
        #expect(model.chats.contains { $0.title == "what's a monad?" })
        // All there after a restart.
        #expect(Set(NotchChat(folder: folder).model.chats.map(\.id)) == [first, second])
        chat.delete(first)
        #expect(model.chats.map(\.id) == [second] && model.messages.count == 2)
        chat.delete(second)
        #expect(model.messages.isEmpty && NotchChat(folder: folder).model.chats.isEmpty)
    }

    /// A double-tapped ⌥⌘ chat is one of Lookup's conversations (user's ask, 2027-01-02).
    @Test func talkedToItAnswersBackWithoutTheModel() async throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let chat = NotchChat(folder: folder)
        chat.send("You so beautiful.")
        for _ in 0..<50 where chat.model.isBusy { try await Task.sleep(for: .milliseconds(20)) }
        #expect(!chat.model.isBusy && chat.model.messages.count == 2)
        let back = try #require(chat.model.messages.last)
        #expect(back.role == .assistant && CrewTalk.shared.used.contains(back.text))
    }

    @Test func aPopUpChatBecomesALookupChat() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let chat = NotchChat(folder: folder), model = chat.model, id = UUID()
        var said: [ChatModel.Message] = [.init(role: .user, text: "who painted it?")]
        chat.take(said, as: id, skill: nil)
        chat.take(said, as: id, skill: nil)  // kept again with nothing new: once
        #expect(model.chats.map(\.title) == ["who painted it?"] && model.chats.first?.last == "who painted it?")
        said.append(.init(role: .assistant, text: "Leonardo."))
        chat.take(said, as: id, skill: nil)
        said += [.init(role: .user, text: "when?"), .init(role: .assistant, text: "About 1503.")]
        chat.take(said, as: id, skill: nil)
        #expect(model.chats.count == 1)
        chat.pick(id)
        #expect(model.messages.map(\.text) == said.map(\.text))
        // Carried on here, then there: neither's words are lost or doubled.
        model.addUser("where is it?")
        model.setAssistant("The Louvre.")
        chat.startNew()
        said += [.init(role: .user, text: "how big?"), .init(role: .assistant, text: "77 by 53 cm.")]
        chat.take(said, as: id, skill: nil)
        let after = NotchChat(folder: folder)
        after.pick(id)
        #expect(after.model.messages.map(\.text) == ["who painted it?", "Leonardo.", "when?", "About 1503.", "where is it?", "The Louvre.", "how big?", "77 by 53 cm."])
        // Deleted in Lookup: more said in the pop-up doesn't bring it back.
        chat.delete(id)
        said.append(.init(role: .user, text: "thanks"))
        chat.take(said, as: id, skill: nil)
        #expect(!model.chats.contains { $0.id == id })
        chat.take([], as: UUID(), skill: nil)
        #expect(model.chats.isEmpty && !chat.has(id))
        // Asked out loud and sent to the dock before any chat opened; a follow-up on its card goes on in it.
        var job = BackgroundJob(question: "why is the sky blue?", kind: .answer, homeBundleID: nil, homePID: nil, conversation: Conversation())
        job.complete(answer: "Sunlight scatters in the air.", conversation: Conversation())
        let docked = BackgroundJobs.Entry(job: job), spoken = UUID()
        chat.take(docked.thread, as: spoken, skill: nil)
        #expect(chat.has(spoken) && model.chats.map(\.title) == ["why is the sky blue?"])
        chat.take(docked.thread + [.init(role: .user, text: "and at sunset?"), .init(role: .assistant, text: "Redder.")], as: spoken, skill: nil)
        chat.pick(spoken)
        #expect(model.messages.count == 4 && model.messages.last?.text == "Redder.")
    }

    /// Deckhand reads aloud itself (user's ask, 2027-01-02).
    @Test func readItAloudReadsTheLastReply() async throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let chat = NotchChat(folder: folder)
        var heard: [String] = []
        chat.read = { heard.append($0); return ReadAloud.reading }
        let id = UUID()
        chat.take([.init(role: .user, text: "a poem about rain"), .init(role: .assistant, text: "Rain on the roof,\nall night.")], as: id, skill: nil)
        chat.pick(id)
        chat.send("read it aloud")
        for _ in 0..<100 where heard.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        #expect(heard == ["Rain on the roof,\nall night."])
        for _ in 0..<100 where chat.model.messages.last?.text != ReadAloud.reading { try await Task.sleep(for: .milliseconds(20)) }
        #expect(chat.model.messages.last?.text == ReadAloud.reading)
    }

    /// No limit (user's ask, 2027-01-02: "why the limit of 3 chats?").
    @Test func everyChatIsKept() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let chat = NotchChat(folder: folder)
        for number in 1...40 {
            chat.model.onClear?()
            chat.model.addUser("question \(number)")
            chat.model.setAssistant("answer \(number)")
            chat.model.onNoted?()
        }
        #expect(chat.model.chats.count == 40)
        // New chat always does something: in an empty one, the cursor.
        chat.model.onClear?()
        let (empty, asked) = (chat.model.chat, chat.model.focusRequest)
        chat.model.onClear?()
        #expect(chat.model.chat == empty && chat.model.focusRequest == asked + 1 && chat.model.chats.count == 40)
        #expect(NotchChat(folder: folder).model.chats.map(\.title) == (1...40).reversed().map { "question \($0)" })
    }

    /// "who dat" about a picture got a made-up name: the rule goes with every question while one is in the chat.
    @Test func questionsAboutAPictureCarryTheRule() {
        let shown = NotchChat.Turn(role: "user", text: "look", image: Data([1]))
        let said = NotchChat.Turn(role: "assistant", text: "Two footballers.", image: nil)
        let asked = NotchChat.Turn(role: "user", text: "who dat", image: nil)
        let seen = NotchChat.messages([shown, said, asked]).compactMap { $0["content"] as? String }
        #expect(seen[1].hasSuffix(NotchChat.pictureRule) && seen[3].hasSuffix(NotchChat.pictureRule + NotchChat.followRule))
        #expect(seen[2] == "Two footballers.")
        #expect(NotchChat.messages([asked]).last?["content"] as? String == "who dat")
    }

    /// An icon dropped from its page is asked about with the page, which later questions still have.
    @Test func whatIsDraggedFromAPageIsAskedAboutWithIt() async throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let page = SourcePage(app: "Google Chrome", title: "bala/deckhand", address: nil, text: "A notch app for the Mac")
        let turns = [NotchChat.Turn(role: "user", text: "what is it", image: Data([1]), page: page), .init(role: "assistant", text: "Its icon.", image: nil),
                     .init(role: "user", text: "who made it", image: nil)]
        let sent = NotchChat.messages(turns).compactMap { $0["content"] as? String }
        #expect(sent[1].contains("A notch app for the Mac") && !sent[3].contains("A notch app"))
        let file = folder.appending(path: "notes.txt")
        try "hello".write(to: file, atomically: true, encoding: .utf8)
        let chat = NotchChat(folder: folder)
        chat.brain = { "no-such-model" }
        chat.ask(about: [file], from: Task { page })
        #expect(chat.model.isBusy)
        for _ in 0..<200 where chat.model.isBusy { try await Task.sleep(for: .milliseconds(50)) }
        #expect(!chat.model.isBusy && chat.model.doing == nil)
        let kept = (try? String(contentsOf: folder.appending(path: "lookup-chats.json"), encoding: .utf8)) ?? ""
        #expect(!kept.contains("A notch app"))
    }

    @Test func onlyTheNewestQuestionCarriesItsWebPages() throws {
        let page = WebPassage(title: "Merlion", url: try #require(URL(string: "https://en.wikipedia.org/wiki/Merlion")), text: "Unveiled in 1972.", source: .wikipedia)
        let old = NotchChat.Turn(role: "user", text: "first", image: nil, web: [page]), new = NotchChat.Turn(role: "user", text: "second", image: nil, web: [page])
        let sent = NotchChat.messages([old, .init(role: "assistant", text: "1972.", image: nil), new]).compactMap { $0["content"] as? String }
        #expect(sent[1] == "first" && sent[2] == "1972.")
        #expect(sent[3].hasPrefix("second") && sent[3].contains("Unveiled in 1972."))
    }

    /// It looks at the screen by itself when the words point there, and not otherwise.
    @Test func looksAtTheScreenOnlyWhenAsked() async throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let chat = NotchChat(folder: folder)
        var looks = 0
        chat.brain = { "no-such-model" }
        chat.look = { looks += 1; return Data([1]) }
        func settle() async throws { for _ in 0..<200 where chat.model.isBusy { try await Task.sleep(for: .milliseconds(50)) } }
        chat.send("who painted the Mona Lisa")
        try await settle()
        #expect(looks == 0)
        chat.model.onLook?()
        try await settle()
        #expect(looks == 1 && chat.model.doing == nil)
        chat.send("what does this error mean?")
        try await settle()
        #expect(looks == 2)
        // With Screen Recording off, the window's words alone will do.
        chat.look = { nil }
        chat.page = { SourcePage(app: "Safari", title: "Notes", address: nil, text: "Error 12") }
        chat.send("summarise this page")
        try await settle()
        #expect(!chat.model.messages.contains { $0.text.hasPrefix("I couldn't see the screen") })
    }

    /// "Look it up" switches Internet Mode on, asks the question before it, and nothing else goes online.
    @Test func lookItUpAsksTheQuestionBeforeItOnline() async throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let chat = NotchChat(folder: folder), internet = InternetMode()
        var looked: [String] = []
        chat.brain = { "no-such-model" }
        chat.model.internet = internet
        chat.lookUp = { question, earlier, reason in looked.append("\(question)|\(earlier ?? "-")|\(reason.rawValue)"); return nil }
        func settle() async throws { for _ in 0..<200 where chat.model.isBusy { try await Task.sleep(for: .milliseconds(50)) } }
        chat.model.thinksHarder = true
        chat.send("Who was the first President of Singapore?")
        #expect(!chat.model.thinksHarder)  // for that one question
        try await settle()
        #expect(looked.isEmpty && !internet.isOn)
        chat.model.onLookUp?()
        try await settle()
        #expect(internet.isOn && looked == ["Who was the first President of Singapore?|-|asked"])
        chat.send("how come?")
        try await settle()
        chat.model.onLookUp?()  // still about the president
        try await settle()
        #expect(looked.count == 2 && looked.last == looked.first)
        chat.send("What is 17 x 23?")
        try await settle()
        #expect(looked.count == 2 && chat.model.doing == nil)
    }

    @Test func unreadableChatsAreSetAsideNotWrittenOver() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try "not json".write(to: folder.appending(path: "lookup-chats.json"), atomically: true, encoding: .utf8)
        #expect(NotchChat(folder: folder).model.chats.isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).contains { $0.hasPrefix("lookup-chats-unreadable") })
    }
}

struct SoundFileTests {
    @Test func everyRecordingIsInTheApp() throws {
        for effect in SoundEffect.allCases {
            #expect(effect.recordings.isEmpty == [.bubble, .beep].contains(effect.kind))
            for name in effect.recordings {
                let url = try #require(Bundle.main.url(forResource: name, withExtension: "wav"), "\(name)")
                let length = try AVAudioPlayer(contentsOf: url).duration
                #expect(length > 0.04 && length < 0.8, "\(name)")
            }
        }
    }

    /// A follow-up asks for more only where more is wanted (user's ask, 2027-01-02).
    @Test func repliesDontRepeat() {
        func rule(after text: String) -> String {
            let turns = [NotchChat.Turn(role: "user", text: "why is the sky blue?", image: nil), .init(role: "assistant", text: "Scattering.", image: nil), .init(role: "user", text: text, image: nil)]
            return String((NotchChat.messages(turns).last?["content"] as? String ?? "").dropFirst(text.count))
        }
        for text in ["tell me more", "why?", "Go on", "ok, what else?", "more details please"] { #expect(rule(after: text) == NotchChat.moreRule, "\(text)") }
        for text in ["make that shorter", "are you sure?", "why is the sea blue?", "more salt or less?"] { #expect(rule(after: text) == NotchChat.followRule, "\(text)") }
        for text in ["ok thanks", "Thank you so much!", "thx"] { #expect(NotchChat.isThanks(text) && rule(after: text).contains("few words"), "\(text)") }
        #expect(!NotchChat.isThanks("thanks, and why is it red at night?") && !NotchChat.isThanks(""))
    }
}
