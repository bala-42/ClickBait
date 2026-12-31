import Foundation
import Testing
@testable import ClickBaitCore

@Suite("How the user writes")
struct WritingMemoryTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("Secrets and scraps are never kept; a longer version replaces the shorter")
    func adding() {
        var memory = WritingMemory()
        func add(_ text: String) -> Bool { memory.add(text, app: "Mail", at: now) }
        #expect(!add("ok, see you"))
        #expect(!add("the wifi password is hunter2 and it works everywhere"))
        #expect(!add("my card is 4111 1111 1111 1111 if you need it"))
        #expect(add("Could we move the Atlas review"))
        #expect(add("Could we move the Atlas review to Thursday?"))
        #expect(add("Could we move the Atlas review"))
        #expect(memory.texts.map(\.text) == ["Could we move the Atlas review to Thursday?"])
        memory.remove(memory.texts[0].id)
        #expect(memory.texts.isEmpty)
    }

    @Test("Old ones go, and there's a limit")
    func limits() {
        var memory = WritingMemory()
        memory.add("This was written a very long time ago", app: nil, at: now.addingTimeInterval(-100 * 86_400))
        for number in 0..<500 { memory.add("Number \(number) of the many things I wrote", app: nil, at: now) }
        #expect(memory.texts.count == WritingMemory.maxTexts && memory.texts[0].text.hasPrefix("Number 499"))
        #expect(!memory.texts.contains { $0.text.hasPrefix("This was") })
    }

    @Test("Examples: the same subject, then the same app, the best one last")
    func examples() {
        var memory = WritingMemory()
        memory.add("Finance sent the Atlas numbers this morning", app: "Notes", at: now)
        memory.add("Thanks so much, speak to you after dinner", app: "Mail", at: now)
        memory.add("Landed safely, will call everyone tonight", app: "WhatsApp", at: now)
        #expect(memory.examples(app: "Mail").last == "Thanks so much, speak to you after dinner")
        #expect(memory.examples(app: "Mail", subject: "write about the Atlas numbers").last == "Finance sent the Atlas numbers this morning")
        #expect(memory.examples(app: "Mail", limit: 50) == ["Thanks so much, speak to you after dinner"])
    }

    @Test("Names come from what was written")
    func names() {
        var memory = WritingMemory()
        memory.add("I like how TypeWhisper handles long names", app: "Notes", at: now)
        #expect(memory.names == ["TypeWhisper"])
    }

    @Test("Only what the user added counts, not what was in the field")
    func typed() {
        let mail = "Dear all, please find the minutes of our last meeting below, and tell me what I missed."
        #expect(WritingMemory.typed(from: mail, to: mail + " Thanks, noted.") == " Thanks, noted.")
        #expect(WritingMemory.typed(from: "", to: "Hello there") == "Hello there")
        #expect(WritingMemory.typed(from: "A long start. " + mail, to: mail + " Thanks.") == " Thanks.")
        #expect(WritingMemory.typed(from: "Hi", to: "Something else, said to Hi") == nil)
        #expect(WritingMemory.typed(from: mail, to: "") == nil)
    }

    @Test("The model carries on the text itself, after the earlier writing and the window's")
    func prompt() {
        #expect(SentenceCompletion.prompt("Hi, I will", past: [], near: nil) == "Hi, I will")
        #expect(SentenceCompletion.prompt("Hi, I will", past: ["One.", "Two."], near: " Priya \n\n Re: Atlas ") == "One.\n\nTwo.\n\nPriya\nRe: Atlas\n\nHi, I will")
        #expect(SentenceCompletion.prompt("Hi", past: [], near: String(repeating: "word ", count: 900)).count < 1_000)
    }

    @Test("Writing for the user: how they write is told as tone, and not for a document")
    func writing() {
        var ask = AskRequest(question: "", screenshotJPEG: Data(), screenshotWidth: 0, screenshotHeight: 0, context: ScreenContext(appName: "Mail"), selectedText: nil)
        ask.writeLike = ["No worries lah, take your time."]
        ask.writeInstruction = "reply saying yes"
        #expect(Prompt.userText(for: ask).contains("- No worries lah, take your time."))
        ask.writeInstruction = "write me the recipe for butter chicken"
        #expect(!Prompt.userText(for: ask).contains("No worries lah"))
    }
}
