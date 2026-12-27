import Testing
@testable import ClickBaitCore

struct DictationWritingTests {
    private func plan(_ heard: String, selection: Bool = false, last: Bool = false, field: Bool = false) -> DictationWriting.Plan {
        DictationWriting.plan(heard: heard, hasSelection: selection, hasLastResult: last, fieldHasText: field)
    }

    @Test func plainWordsAreTyped() {
        #expect(plan("see you at three tomorrow") == .type("see you at three tomorrow"))
        #expect(plan("make sure to bring snacks") == .type("make sure to bring snacks"))
        #expect(plan("we need more formal training") == .type("we need more formal training"))
    }

    @Test func typeAlwaysTypes() {
        #expect(plan("type reply all when you can") == .type("reply all when you can"))
        #expect(plan("type make it shorter", selection: true) == .type("make it shorter"))
    }

    /// Said to Claude in VS Code, or simply a sentence: typed (2026-12-26, they went to the writing model).
    @Test func sentencesThatStartLikeRequestsAreTyped() {
        for said in ["answer is five I think", "write that down and call me later", "give it to him tomorrow", "fix this bug in the login page",
                     "that formal dinner is at eight"] {
            #expect(plan(said, field: true) == .type(said))
        }
        for said in ["write a test for this", "make it shorter and change the colour", "rewrite the login page"] {
            #expect(DictationWriting.plan(heard: said, hasSelection: false, hasLastResult: false, fieldHasText: true, toAssistant: true) == .type(said))
        }
    }

    @Test func wordsOverASelectionReplaceIt() {
        #expect(plan("see you at three tomorrow", selection: true) == .type("see you at three tomorrow"))
        #expect(plan("can you fix the grammar", selection: true) == .write(instruction: "can you fix the grammar", subject: .selection))
    }

    @Test func theScreenIsWhatsNearTheCursor() {
        let parts = (0..<100).map { "mail \($0)" } + ["the open message"]
        #expect(DictationWriting.screen(parts, cursorAt: 101, limit: 40).hasSuffix("the open message"))
        #expect(DictationWriting.screen(parts, cursorAt: nil, limit: 6) == "mail 0")
    }

    @Test func aRequestOverASelectionReworksIt() {
        #expect(plan("make this punchier", selection: true) == .write(instruction: "make this punchier", subject: .selection))
        #expect(plan("in spanish please", selection: true) == .write(instruction: "in spanish please", subject: .selection))
    }

    @Test func requestsWriteFromTheScreen() {
        #expect(plan("reply to this email and ask what they use it for") == .write(
            instruction: "reply to this email and ask what they use it for", subject: .screen))
        #expect(plan("write a thank you note to Sam") == .write(instruction: "write a thank you note to Sam", subject: .screen))
    }

    @Test func itIsTheLastResultThenTheDraftThenTheScreen() {
        let ask = "give it to me in point form"
        #expect(plan(ask, last: true, field: true) == .write(instruction: ask, subject: .lastResult))
        #expect(plan(ask, field: true) == .write(instruction: ask, subject: .field))
        #expect(plan(ask) == .write(instruction: ask, subject: .screen))
        #expect(plan("make it more formal", field: true) == .write(instruction: "make it more formal", subject: .field))
    }

    @Test func parsesOnlyRealText() {
        #expect(DictationWriting.parse(#"{"text": "• One\n• Two"}"#) == "• One\n• Two")
        #expect(DictationWriting.parse(#"{"text": ""}"#) == nil)
        #expect(DictationWriting.parse("sorry") == nil)
    }

    /// A recipe is the whole recipe in any app; a message stays a message, signed.
    @Test func documentsAreWrittenWhole() {
        #expect(["write me the recipe for butter chicken", "write a packing list for Japan", "write a short essay about the sky"].allSatisfy(DictationWriting.isDocument))
        #expect(!["reply with the list of dates", "write an email about the plan", "write her back that I'm late"].contains(where: DictationWriting.isDocument))
        var ask = AskRequest(question: "", screenshotJPEG: .init(), screenshotWidth: 0, screenshotHeight: 0, context: ScreenContext(appName: "WhatsApp"))
        ask.writeInstruction = "write me the recipe for butter chicken"
        ask.writeAs = "Sam"
        #expect(Prompt.userText(for: ask).contains(DictationWriting.documentStyle) && !Prompt.userText(for: ask).contains("Sam"))
        ask.writeScreen = "Mum: what's for dinner?"
        #expect(!Prompt.userText(for: ask).contains("what's for dinner"))
        ask.writeInstruction = "write her back that I'm late"
        #expect(Prompt.userText(for: ask).contains("a chat message") && Prompt.userText(for: ask).contains("The user's name: Sam"))
    }
}
