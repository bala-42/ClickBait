import Testing
@testable import ClickBaitCore

@Suite("The user's own words")
struct OwnWordsTests {
    let own = OwnWords("TypeWhisper, Cotypist, Deckhand, Will, cube control = kubectl, my address = 12 Orchard Road")

    @Test("Said as separate words, with their punctuation, ending and spacing kept", arguments: [
        ("I tried type whisper today.", "I tried TypeWhisper today."),
        ("Type whisper, then Typewhisper's site", "TypeWhisper, then TypeWhisper's site"),
        ("open (type-whisper)\nnow", "open (TypeWhisper)\nnow"),
        ("two type whispers", "two TypeWhispers"),
        ("the deck hand app", "the Deckhand app"),
        ("run cube control now", "run kubectl now"),
        ("Send it to my address.", "Send it to 12 Orchard Road."),
    ])
    func spelled(said: String, written: String) { #expect(own.spell(said) == written) }

    @Test("Near misses of a made-up word, without taking the words beside it", arguments: [
        ("type whisperer is good", "TypeWhisper is good"),
        ("go to type whisper is it", "go to TypeWhisper is it"),
        ("try to type whispa", "try to TypeWhisper"),
        ("tipe whisper is new", "TypeWhisper is new"),
        ("Tight whisper.", "TypeWhisper."),
    ])
    func near(said: String, written: String) { #expect(own.spell(said) == written) }

    @Test("Everything else is left alone", arguments: [
        "Will you type it? Whisper it.", "I will use a typewriter", "type, whisper", "She works on deck, hand over hand", "", "  two  spaces ",
        "a copyist", "type a whisper", "Quiet whisper", "a tight whisper", "Tight squeeze",
    ])
    func untouched(text: String) { #expect(own.spell(text) == text) }

    @Test("Names on screen: made-up ones, most written first, none from code")
    func screen() {
        let names = Dictation.screenNames([
            ("WhatsApp", "Google Chrome"), ("TypeWhisper turns speech into finished text", "Google Chrome"), ("TypeWhisper", "Google Chrome"),
            ("Download for Mac, GPLv3 or PDF", "Google Chrome"), ("struct ActionButton: View", "Code"), ("DE iOS LinkedIn", nil),
        ])
        #expect(names == ["TypeWhisper", "WhatsApp", "LinkedIn"])
        let words = OwnWords("Cotypist").adding(screen: names)
        #expect(words.words == ["Cotypist", "TypeWhisper", "WhatsApp", "LinkedIn"])
        #expect(words.spell("I tried type whisper on whats app") == "I tried TypeWhisper on WhatsApp")
        #expect(words.spell("it's linked in the document") == "it's linked in the document")
        #expect(words.spell("my linkedin page") == "my LinkedIn page")
    }

    @Test("Nothing listed changes nothing; odd entries are skipped")
    func list() {
        #expect(OwnWords("").spell("type whisper") == "type whisper" && OwnWords("").prompt(with: "Atlas.") == "Atlas.")
        #expect(OwnWords(" , = ,\nTypeWhisper,, TypeWhisper").words == ["TypeWhisper"])
        #expect(own.words == ["TypeWhisper", "Cotypist", "Deckhand", "Will", "kubectl", "12 Orchard Road"])
    }

    @Test("Names seen earlier stay, after the ones on screen now, up to a limit")
    func kept() {
        #expect(Dictation.keeping(["WhatsApp"], over: ["TypeWhisper", "WhatsApp"]) == ["WhatsApp", "TypeWhisper"])
        #expect(Dictation.keeping([], over: ["TypeWhisper"]) == ["TypeWhisper"])
        let many = Dictation.keeping(["TypeWhisper"], over: (0..<100).map { "NameNumber\($0)" })
        #expect(many.count == Dictation.maxKeptNames && many.first == "TypeWhisper")
        let prompt = OwnWords("").adding(screen: many).prompt(with: nil) ?? ""
        #expect(prompt.split(separator: ". ")[0].trimmingCharacters(in: [".", " "]).components(separatedBy: ", ").allSatisfy(many.contains))
    }

    @Test("Whisper's prompt starts with them and stays short")
    func prompt() throws {
        let prompt = try #require(own.prompt(with: String(repeating: "word ", count: 200) + "Hi Priya,"))
        #expect(prompt.hasPrefix("TypeWhisper, Cotypist") && prompt.hasSuffix("Hi Priya,") && prompt.count <= Dictation.maxHintCharacters)
    }
}
