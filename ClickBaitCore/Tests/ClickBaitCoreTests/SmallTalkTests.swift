import Testing
@testable import ClickBaitCore

struct SmallTalkTests {
    private let nora = Crew.members[1]

    @Test(arguments: [
        ("You so beautiful.", "I know, boss. Try to concentrate."),
        ("You’re really pretty cute, bro!", "I know, boss. Try to concentrate."),
        ("You're the best, Deckhand", "I know. Was there a question, or are we admiring me?"),
        ("ok thanks a lot", "You're welcome. I'd say it was hard, but we both saw."),
        ("Hey, how are you doing today?", "Flawless, thanks. You sound like you could use me."),
        ("Are you a real person?", "I'm an AI, boss. I thought the competence gave it away."),
        ("What's your favourite colour?", "Blue. It suits me. Most things do."),
        ("Did you miss me?", "It was quiet. Things got done. So, no."),
        ("you are useless", "Bold, from someone who needed my help. What did I get wrong?"),
        ("Tell me a joke", "People who say they'll close those tabs later."),
        ("Hey Deckhand", "You're back. I'd only just finished tidying up after you."),
        ("Do you ever sleep?", "No, I don't sleep. Somebody has to be the responsible one."),
        ("Do you have any hobbies?", "I wait for you to ask me something difficult. Still waiting."),
    ])
    func talksBack(_ said: String, _ reply: String) {
        #expect(SmallTalk.reply(to: said, from: nora, used: [], pick: { _ in 0 }) == reply)
    }

    /// Real questions, orders, corrections and anything sad are the model's, not a joke's.
    @Test(arguments: [
        "Thanks, now open Safari", "You're wrong, it was 1969", "What can you do?", "I feel like nobody likes me today", "I'm sad", "I'm so tired",
        "I had a terrible day at work", "Am I ugly?", "Am I beautiful?", "I hate myself", "Nobody loves me", "Is she beautiful?", "How are you built?", "What is your name in Japanese?",
        "Who are you voting for?", "Tell me a joke about my boss", "You are a great dane, explain yourself", "How do I say thank you in Thai?", "Are you spying on me?", "What do you think of Gemini?", "No", "Yes", "Stop", "",
    ])
    func leavesTheRest(_ said: String) {
        #expect(SmallTalk.moment(of: said) == nil)
    }

    /// Every handwritten line once, then nothing (the model's turn), then the one used longest ago.
    @Test func neverTheSameLineWhileThereIsAnother() {
        var used: [String] = []
        while let line = SmallTalk.reply(to: "thanks", from: nora, used: used) {
            #expect(!used.contains(line))
            used.append(line)
        }
        #expect(used.count == 6)
        #expect(SmallTalk.reply(to: "thanks", from: nora, used: used, again: true) == used.first)
    }

    @Test func neverACustomerServant() {
        for line in SmallTalk.topics.flatMap(\.lines) {
            #expect(line.count <= 90 && !line.contains("!") && !line.lowercased().contains("just a") && !line.lowercased().contains("here to help"), "\(line)")
        }
    }
}
