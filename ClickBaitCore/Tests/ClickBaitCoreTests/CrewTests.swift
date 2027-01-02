import Foundation
import Testing
@testable import ClickBaitCore

struct CrewTests {
    @Test func sixteenPeopleEachWithTheirOwnWords() {
        #expect(Crew.members.count == 16 && Set(Crew.members.map(\.id)).count == 16 && Crew.member(Crew.first)?.name == "Nora")
        for member in Crew.members {
            for moment in Crew.Moment.allCases {
                #expect(SmallTalk.lines(for: moment, of: member).count >= 2, "\(member.name): \(moment)")
            }
        }
        let all = Crew.members.flatMap { member in member.lines.values.joined() }
        #expect(Set(all).count == all.count, "a line said by two people, or twice")
    }

    /// Nothing that sounds as if they'd been watching, or that only a servant would say; Hush keeps to three words.
    @Test func theirLinesKeepTheRules() {
        for member in Crew.members {
            for line in member.lines.values.joined() {
                #expect(line.count <= 110, "\(line)")
                #expect(member.says(line), "\(line)")
                let low = line.lowercased()
                for word in ["just a", "here to help", "i saw", "i can see", "your screen", "your files", "assistant", "fat", "ugly", "stupid", "kill", "elementary", "offer you can't"] {
                    #expect(!low.split(whereSeparator: { !$0.isLetter && $0 != "'" && $0 != " " }).joined().contains(" " + word + " "), "\(member.name): \(line)")
                }
            }
            #expect(member.lines[.identity].map { $0.allSatisfy { $0.contains("AI") } } ?? true, "\(member.name) must say what they are")
        }
    }

    @Test(arguments: [
        ("Magnus, what do you think?", "magnus", "What do you think?"), ("Hey Professor Greer, how do I spell rhythm?", "greer", "How do I spell rhythm?"),
        ("Kit!", "kit", "hello"), ("don salvo: open Safari", "salvo", "Open Safari"), ("Okay, Maeve. Good night.", "maeve", "Good night."),
    ])
    func calledByName(_ said: String, _ id: String, _ rest: String) {
        let called = Crew.addressed(in: said)
        #expect(called?.member.id == id && called?.rest == rest)
    }

    @Test(arguments: ["Miles to kilometres", "Kit Kat calories", "Hush!", "Who is Vera Lynn?", "What is Juno?", "Holmes and Watson author", "Sterling silver price", "Email Nora, please", ""])
    func namesThatArentCalls(_ said: String) {
        #expect(Crew.addressed(in: said) == nil)
    }

    @Test func choosingSomebody() {
        #expect(Crew.chosen(in: "Switch to Maeve.")?.id == "maeve" && Crew.chosen(in: "Can I talk to the Professor Greer please?")?.id == "greer")
        #expect(Crew.chosen(in: "Get me Don Salvo")?.id == "salvo")
        #expect(Crew.chosen(in: "Switch to Safari") == nil && Crew.chosen(in: "Talk to Nora about the budget") == nil && Crew.chosen(in: "Convert this to miles") == nil)
    }

    @Test func askedWhatTheyThink() {
        #expect(Crew.isPersonal("What do you think?") && Crew.isPersonal("Tell me a story") && Crew.isPersonal("Wish me luck"))
        #expect(!Crew.isPersonal("What do you think of this email?") && !Crew.isPersonal("How do I spell rhythm?"))
    }

    @Test func onlyNewLinesInCharacterAreSaid() throws {
        let magnus = try #require(Crew.member("magnus")), hush = try #require(Crew.member("hush"))
        #expect(Crew.accepted("\"The stars are patient. I am not.\"", from: magnus, used: []) == "The stars are patient. I am not.")
        for reply in ["", "How can I help you today?", "I can see you typing.", "I think you're absolutely right.", "I noticed you were late.", "Your desktop is a ruin.", "Just a cursor companion.", "Well done! 🎉", "One\nTwo",
                      "Gratitude. How terribly mortal of you.", String(repeating: "word ", count: 40)] {
            #expect(Crew.accepted(reply, from: magnus, used: []) == nil, "\(reply)")
        }
        #expect(Crew.accepted("The patient stars, and I am not.", from: magnus, used: ["The stars are patient tonight."]) == nil)
        #expect(Crew.accepted("Soft rain.", from: hush, used: []) != nil && Crew.accepted("The rain is soft tonight.", from: hush, used: []) == nil)
    }

    @Test func whatTheyKnowIsOnlyWhatWasShared() throws {
        let kit = try #require(Crew.member("kit"))
        #expect(!Crew.sheet(for: kit, user: nil).contains("Things they've told you"))
        #expect(Crew.sheet(for: kit, user: "Sam", known: ["I passed my exam"]).contains("- I passed my exam"))
        let examples = Crew.examples(for: kit)
        #expect(examples.count == 12 && examples.map(\.role).prefix(2) == [.user, .assistant])
    }

    @Test(arguments: ["I'm so sad", "I feel really lonely tonight.", "I had a terrible day at work", "I hate myself", "Nobody loves me"])
    func heavyThingsGetNoJokes(_ said: String) throws {
        let line = try #require(SmallTalk.comfort(for: said))
        #expect(!Crew.members.contains { $0.lines.values.joined().contains(line) } && SmallTalk.moment(of: said) == nil)
    }

    @Test func dangerGetsPeople() throws {
        for said in ["I want to kill myself", "I don't want to be alive anymore", "I've been thinking about ending it all"] {
            #expect(try #require(SmallTalk.comfort(for: said)).contains("emergency number"))
        }
        for said in ["How do I kill a process?", "My battery died", "I feel like a pizza", "Why am I sad when it rains?", "kill it", "The server is down"] { #expect(SmallTalk.comfort(for: said) == nil, "\(said)") }
    }

    @Test func theModelGetsTheirSheetAndRoom() {
        var ask = AskRequest(question: "thanks", screenshotJPEG: Data(), screenshotWidth: 0, screenshotHeight: 0, context: ScreenContext(appName: "Mail"))
        ask.banter = "You are Kit."
        #expect(Prompt.system(for: ask) == "You are Kit." && Prompt.userText(for: ask) == "thanks")
        let body = OllamaProvider.chatBody(for: ask, model: "qwen3.5:9b")
        #expect(body["format"] == nil && (body["options"] as? [String: Any])?["temperature"] as? Double == 0.8)
    }
}
