import Testing
@testable import ClickBaitCore

/// Filler taken out before the tidy-up ("hi, just" is filler: user, 2026-10-25).
struct DictationFillerTests {
    @Test func fillerOpenersAndHesitationsGo() {
        #expect(Dictation.withoutFillers("Yeah, umm, hi, just send it to Priya.") == "Send it to Priya.")
        #expect(Dictation.withoutFillers("Hi, just checking the build is green") == "Checking the build is green")
        #expect(Dictation.withoutFillers("so um I think it works") == "I think it works")
        #expect(Dictation.withoutFillers("The tests, erm, pass now") == "The tests pass now")
    }

    @Test func realWordsStay() {
        #expect(Dictation.withoutFillers("Yeah, sounds good") == "Yeah, sounds good")
        #expect(Dictation.withoutFillers("So I think we should ship") == "So I think we should ship")
        #expect(Dictation.withoutFillers("I just finished it, I like it") == "I just finished it, I like it")
        #expect(Dictation.withoutFillers("Hi Priya, see you at 3") == "Hi Priya, see you at 3")
        #expect(Dictation.withoutFillers("yeah okay") == "yeah okay")  // nothing else said: kept
        #expect(Dictation.withoutFillers("umm") == "umm")
    }

    @Test func asidesAndStuttersGo() {
        #expect(Dictation.withoutFillers("It's, you know, a bit slow") == "It's a bit slow")
        #expect(Dictation.withoutFillers("Can you, like, open the the Downloads folder?") == "Can you open the Downloads folder?")
        #expect(Dictation.withoutFillers("I, I want to send it, you know.") == "I want to send it.")
        #expect(Dictation.withoutFillers("Um, what is this?") == "What is this?")
        for kept in ["Do you know what I mean?", "I like it, and you know it", "He said that that was fine", "What it is is slow",
                     "Fruit like apples, pears", "Right click the file", "yes", "okay, yes"] {
            #expect(Dictation.withoutFillers(kept) == kept)
        }
    }

    /// VS Code's terminal says nothing of its text: the last dictation stands in for it.
    @Test func aSpaceBetweenTwoDictations() {
        func put(_ text: String, field: String?, last: String?, untouched: Bool) -> String {
            Dictation.joined(text, after: Dictation.before(field: field, lastTyped: last, untouched: untouched))
        }
        #expect(put("It works.", field: nil, last: "First one.", untouched: true) == " It works.")
        #expect(put("It works.", field: "", last: "First one.", untouched: true) == " It works.")
        #expect(put("It works.", field: nil, last: "I think", untouched: true) == " it works.")
        #expect(put("It works.", field: nil, last: "Sent.", untouched: false) == "It works.")
        #expect(put("It works.", field: "Its own words. ", last: "First one.", untouched: true) == "It works.")
        #expect(put("It works.", field: nil, last: nil, untouched: false) == "It works.")
    }

    @Test func theUsersOwnWords() {
        #expect(Dictation.withoutFillers("It is kind of broken, you see", extra: ["kind of", "you see"]) == "It is broken,")
    }

    @Test func theTidyIsKeptWhenOnlyFillerWasDropped() {
        let heard = Dictation.withoutFillers("Yeah, umm, so, hi, just, okay, send it")
        #expect(Dictation.parseTidy(#"{"text": "Send it."}"#, raw: heard) == "Send it.")
    }
}
