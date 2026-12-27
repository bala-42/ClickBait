import Testing
@testable import ClickBaitCore

/// "who is Steve Jobs?" then "elaborate": the follow-up stays about Steve Jobs (2026-10-25).
struct FollowUpOffScreenTests {
    @Test func vagueFollowUpsStayOffTheScreen() {
        for question in ["elaborate", "tell me more", "why?", "elaborate on that", "and his early life?", "what about this one?"] {
            #expect(!ScreenNeed.followUpNeedsScreen(question), "\(question)")
        }
    }

    @Test func followUpsNamingTheScreenGetIt() {
        for question in ["what's in this window?", "where do I click?", "what's on my screen?", "what about the highlighted part",
                         "where is the share button"] {
            #expect(ScreenNeed.followUpNeedsScreen(question), "\(question)")
        }
    }

    @Test func aConversationKnowsItGaveCode() {
        var talk = Conversation()
        talk.append(user: "tell me about \"code\"", assistantSpeech: "It says \"code\": here.")
        #expect(!talk.hasCode)
        talk.append(user: "write python snake game", assistantSpeech: "Here it is.", code: "print(1)", language: "python")
        #expect(talk.hasCode)
    }

    /// What's said on a snake game's card, and what does point at the screen.
    @Test func followUpsToSomethingMadeStayOffTheScreen() {
        for question in ["add a start button", "make the window bigger", "make it faster", "add a score", "how do I run it", "can you explain the code",
                         "change the colour of the snake", "why did you use pygame", "add sound when it eats the food", "make it two player"] {
            #expect(ScreenNeed.inChat(question, talking: true) != .look, "\(question)")
            #expect(!TutorialQuestion.isLocatingRequest(question), "\(question)")
        }
        for question in ["what does this error on my screen mean", "what's on my screen"] {
            #expect(ScreenNeed.inChat(question, talking: true) == .look, "\(question)")
        }
    }

    @Test func askingForMoreIsAboutTheLastAnswer() {
        for question in ["tell me more", "elaborate", "go on", "can you explain more?", "tell me more about it", "more details please"] {
            #expect(ScreenNeed.asksForMore(question), "\(question)")
        }
        for question in ["what is a palindrome", "where is the more button", "who is Steve Jobs"] {
            #expect(!ScreenNeed.asksForMore(question) || ScreenNeed.followUpNeedsScreen(question), "\(question)")
        }
    }
}
