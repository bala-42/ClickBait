import Testing
@testable import ClickBaitCore

struct ReadAloudTests {
    @Test(arguments: ["read it aloud", "Read the poem aloud.", "Read the poem allowed?", "can you read it out loud please", "read me the poem", "Read it to me", "recite the poem",
                      "say it out loud", "read it", "read it again", "read aloud", "Could you read your last answer aloud?", "please read the whole thing out loud", "read it out"])
    func whatsThere(_ said: String) { #expect(ReadAloud.ask(in: said) == .existing(pointing: false)) }

    @Test(arguments: ["read this aloud", "read this to me", "read the selected text out loud", "read that aloud"])
    func whatsPointedAt(_ said: String) { #expect(ReadAloud.ask(in: said) == .existing(pointing: true)) }

    @Test(arguments: ["write a poem about rain and read it aloud", "read the second paragraph aloud", "tell me a story and read it out loud", "can you translate it to French and say it aloud",
                      "read the article on my screen out loud"])
    func writtenOrFoundFirst(_ said: String) { #expect(ReadAloud.ask(in: said) == .answer) }

    @Test(arguments: ["how do I make my Mac read text aloud", "read the error on my screen", "what does it say", "say hello to Sam", "write a poem", "read out every menu name in the menu bar",
                      "is reading aloud good for children", "say it in French", "speak", "read", "find the article I read", "no phones allowed", "is it allowed", "did you read it"])
    func notThese(_ said: String) { #expect(ReadAloud.ask(in: said) == nil) }

    @Test func itsOwnWords() {
        #expect(ReadAloud.ask(in: "Read this aloud: The sea is calm.\nThe tide is full.") == .text("The sea is calm.\nThe tide is full."))
        #expect(ReadAloud.ask(in: "read this out loud\nRoses are red") == .text("Roses are red"))
        #expect(ReadAloud.ask(in: "Note: read the contract") == nil)
    }

    @Test func stopping() {
        #expect(ReadAloud.isStop("stop") && ReadAloud.isStop("Stop reading.") && ReadAloud.isStop("stop talking please") && !ReadAloud.isStop("stop the timer"))
    }

    @Test func aPoemLineByLine() {
        #expect(ReadAloud.pieces("## The Sea\n\nThe *sea* is **calm** tonight,\nThe tide is full. The moon lies fair\n\n---\n```\nx = 1\n```\n- by [Arnold](https://a.b)") ==
            ["The Sea", "The sea is calm tonight,", "The tide is full.", "The moon lies fair", "by Arnold"])
        #expect(ReadAloud.pieces("2 * 3 * 4 is 24") == ["2 * 3 * 4 is 24"])
    }
}
