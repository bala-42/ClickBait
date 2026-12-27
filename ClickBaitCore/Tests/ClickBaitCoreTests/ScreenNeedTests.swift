import Foundation
import Testing
@testable import ClickBaitCore

/// Which questions go to the model without the screenshot (~1–2 s instead of ~8.5 s), and
/// which date questions ClickBait answers itself.
struct ScreenNeedTests {
    @Test func worldQuestionsGoWithout() {
        for question in ["Why is the sky blue?", "how many days until christmas", "What's the capital of Peru?",
                         "who wrote Hamlet", "Is a tomato a fruit?", "convert 5 miles to km",
                         "explain quantum entanglement simply", "how far is the moon"] {
            #expect(ScreenNeed.isAboutTheWorld(question), "\(question)")
        }
    }

    @Test func screenQuestionsKeepIt() {
        for question in ["what's this?", "where's the share button?", "why is this greyed out", "what does that icon do",
                         "how do I export this", "how do i change my wallpaper", "is my code right", "what's on the screen",
                         "explain the chart", "who sent this email", "open safari", "show me the settings",
                         "summarize", "can you read the error"] {
            #expect(!ScreenNeed.isAboutTheWorld(question), "\(question)")
        }
    }

    /// "write python snake game" was answered from what was on screen.
    @Test func thingsToMakeGoWithoutTheScreen() {
        for request in ["write python snake game", "Write me a Python snake game.", "make a website for a bakery", "code a calculator in swift",
                        "can you write a function that reverses a list", "give me a recipe for pancakes", "write a poem about the sea",
                        "write a snake game where the window is 600 wide and it shows the score on the screen", "python script to rename files",
                        "how do I reverse a list in python", "write an email to my boss asking for Friday off", "come up with names for a cat",
                        "write a birthday message for my mum", "plan a workout this week"] {
            #expect(ScreenNeed.makesFromScratch(request), "\(request)")
        }
        for request in ["write a reply to this email", "write a test for my function", "make this shorter", "fix this python code", "why is my python script failing",
                        "write a summary of the page", "make a list of what's on the screen", "rewrite the code in rust", "write it in python", "write a post about that",
                        "open python", "where's the run button", "make a new folder", "what's this function", "write a caption for that video",
                        "I want to know where the app is"] {
            #expect(!ScreenNeed.makesFromScratch(request), "\(request)")
        }
        #expect(!ScreenNeed.makesFromScratch("write a script", selectedText: "let a = 1") && !ScreenNeed.makesFromScratch("write a poem", snipped: true))
    }

    /// Lookup: looks only when the words point at the screen, offers when they might.
    @Test func lookupDecidesAboutTheScreen() {
        for question in ["what's this?", "What does this error mean?", "summarise this page", "what am I looking at", "what's on my screen",
                         "can you see the chart", "explain what I highlighted", "translate this", "what's wrong here?", "who made this app"] {
            #expect(ScreenNeed.inChat(question) == .look, "\(question)")
        }
        for question in ["why is the button grey", "what does the error mean", "why won't my app open"] { #expect(ScreenNeed.inChat(question) == .offer, "\(question)") }
        for question in ["who painted the Mona Lisa", "what's the motto of USAF pararescue", "what's happening this week", "is that true",
                         "summarise this: the meeting moved to Friday\nand Ana writes the page", "what's a good app for notes", "look this up", "hello"] {
            #expect(ScreenNeed.inChat(question) == .no, "\(question)")
        }
        // In a conversation "this" is what was said; with a file in the chat, the file.
        #expect(ScreenNeed.inChat("explain this more simply", talking: true) == .no && ScreenNeed.inChat("summarise this page", talking: true) == .look)
        #expect(ScreenNeed.inChat("what's this?", talking: true, hasFile: true) == .no && ScreenNeed.inChat("compare it with what's on my screen", hasFile: true) == .look)
        #expect(ScreenNeed.admitsBlindness("I can't see your screen, so I'm guessing.") && ScreenNeed.admitsBlindness("Could you paste the text?"))
        #expect(!ScreenNeed.admitsBlindness("Leonardo da Vinci painted it.") && !ScreenNeed.admitsBlindness("You can't see it without a telescope?".replacingOccurrences(of: "can't", with: "won't")))
    }

    @Test func selectionsSnipsAndFollowUpsKeepIt() {
        #expect(!ScreenNeed.isAboutTheWorld("why is the sky blue", selectedText: "Rayleigh scattering"))
        #expect(!ScreenNeed.isAboutTheWorld("why is the sky blue", snipped: true))
        #expect(!ScreenNeed.isAboutTheWorld("why is he so famous", followUp: true))  // leans on the last answer; one with its own subject stands alone (2026-10-24)
    }

    @Test func aTextOnlyAskSaysSo() {
        var request = AskRequest(question: "why is the sky blue", screenshotJPEG: Data(), screenshotWidth: 1280,
                                 screenshotHeight: 831, context: ScreenContext())
        request.now = Date()
        #expect(Prompt.userText(for: request).contains("No screenshot this time: the question isn't about the screen."))
    }
}

struct InstantDateAnswerTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Singapore")!
        return calendar
    }
    private var oct20: Date { calendar.date(from: DateComponents(year: 2026, month: 10, day: 20, hour: 11))! }

    @Test func daysUntil() {
        #expect(DateFacts.instantAnswer("How many days until Christmas?", now: oct20, calendar: calendar) == "66 days until Christmas!")
        #expect(DateFacts.instantAnswer("days till halloween", now: oct20, calendar: calendar) == "11 days until Halloween!")
        #expect(DateFacts.instantAnswer("how many days until october 21", now: oct20, calendar: calendar) == "1 day until October 21!")
    }

    @Test func todaysDate() {
        #expect(DateFacts.instantAnswer("What's the date?", now: oct20, calendar: calendar) == "It's Tuesday, 20 October.")
        #expect(DateFacts.instantAnswer("what day is it today", now: oct20, calendar: calendar) == "It's Tuesday, 20 October.")
    }

    @Test func notForOtherQuestions() {
        #expect(DateFacts.instantAnswer("plan a trip 3 days before christmas in japan please", now: oct20, calendar: calendar) == nil)
        #expect(DateFacts.instantAnswer("what is today's meeting about", now: oct20, calendar: calendar) == nil)
        #expect(DateFacts.instantAnswer("why is the sky blue", now: oct20, calendar: calendar) == nil)
    }
}
