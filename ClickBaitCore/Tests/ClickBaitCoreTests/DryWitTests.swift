import Testing
@testable import ClickBaitCore

struct DryWitTests {
    @Test func aLightSubjectGetsOneDryLine() {
        let first = DryWit.remark(question: "Why do cats knock things off tables?", answer: "Mostly play and curiosity.", pick: { _ in 0 })
        #expect(first == "The cat, naturally, has declined to comment.")
        #expect(DryWit.remark(question: "Why do cats knock things off tables?", answer: "Mostly play.", used: [first ?? ""], pick: { _ in 0 }) != first)
        // The only line on its subject isn't said twice running.
        let yawn = DryWit.remark(question: "Why are yawning people everywhere?", answer: "It spreads.")
        #expect(yawn != nil && DryWit.remark(question: "What is a yawn?", answer: "It spreads.", used: [yawn ?? ""]) == nil)
    }

    @Test(arguments: [
        ("Why did my cat stop eating?", "Cats can go off their food."),  // theirs
        ("Can dogs eat grapes? What happens?", "Grapes are toxic to dogs. Call a vet."),  // the answer is serious
        ("What are the signs a dog is dying?", "It may rest more."),
        ("Why won't the printer print?", "Check the cable."),
        ("What was the Moon crash of 2019?", "A lander came down hard."),
        ("Who was Anne Frank?", "A Jewish girl who kept a diary."),  // no listed subject
        ("¿Cómo hacer pizza en casa?", "Mezcla la harina."),
        ("How do I clear cookies and free up disk space?", "Open Settings."),  // another meaning
        ("What's the category of this word?", "It's a noun."),  // "cat" only as a whole word
    ])
    func staysPlain(_ question: String, _ answer: String) {
        #expect(DryWit.remark(question: question, answer: answer) == nil)
    }

    @Test func aPlainFactGetsCheekNowAndThen() {
        let question = "How tall is the Eiffel Tower?", answer = "It's about 330 metres, antennas and all."
        #expect(DryWit.remark(question: question, answer: answer, pick: { _ in 0 }) == "You're welcome, boss.")
        #expect(DryWit.remark(question: question, answer: answer, pick: { _ in 1 }) == nil)
        #expect(DryWit.remark(question: "Who designed the camp at Auschwitz?", answer: "Karl Bischoff.", pick: { _ in 0 }) == nil)
        #expect(DryWit.remark(question: "How do I tell someone it's over?", answer: "Be kind and direct.", pick: { _ in 0 }) == nil)
    }

    @Test func everyLineIsShortAndDry() {
        for line in DryWit.general + DryWit.topics.flatMap(\.lines) {
            #expect(line.count <= 90 && !line.contains("!") && line.hasSuffix("."), "\(line)")
        }
    }
}
