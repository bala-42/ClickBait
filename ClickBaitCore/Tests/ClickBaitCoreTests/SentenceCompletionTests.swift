import Foundation
import Testing
@testable import ClickBaitCore

@Suite("Finish my sentence")
struct SentenceCompletionTests {
    typealias Sut = SentenceCompletion

    @Test("Offered in text areas at the end of a line, never for passwords, code or commands")
    func offers() {
        #expect(Sut.offers(role: "AXTextArea", subrole: nil, app: "Mail", next: nil))
        #expect(Sut.offers(role: "AXTextArea", subrole: nil, app: "Notes", next: "\n"))
        #expect(!Sut.offers(role: "AXTextArea", subrole: nil, app: "Notes", next: "a"))
        #expect(!Sut.offers(role: "AXTextField", subrole: nil, app: "Safari", next: nil))
        #expect(!Sut.offers(role: "AXTextArea", subrole: "AXSecureTextField", app: "Safari", next: nil))
        for app in ["Terminal", "iTerm2", "Code", "Xcode", "Cursor"] { #expect(!Sut.offers(role: "AXTextArea", subrole: nil, app: app, next: nil)) }
    }

    @Test("The text to continue: two words on the line at least, no spaces at the end, whole words at the start")
    func context() {
        #expect(Sut.context("Could we move the ") == "Could we move the")
        #expect(Sut.context("Dear Ana,\n\nThank you") == "Dear Ana,\n\nThank you")
        #expect(Sut.context("Hi") == nil)
        #expect(Sut.context("Dear Ana,\n") == nil)
        #expect(Sut.context("12 34 56") == nil)
        let long = String(repeating: "word ", count: 600) + "and then"
        let text = Sut.context(long)
        #expect(text?.hasPrefix("word ") == true && text?.hasSuffix("and then") == true)
        #expect((text?.count ?? 0) <= Sut.maxContext)
    }

    @Test("Whole words up to the end of the sentence, on one line")
    func suggestion() {
        #expect(Sut.suggestion(" payment from 30 da", after: "Could we move the", cut: true) == " payment from 30")
        #expect(Sut.suggestion(" payment from 30 da", after: "Could we move the ", cut: true) == "payment from 30")
        #expect(Sut.suggestion("eement says 15 days.", after: "but our agr", cut: false) == "eement says 15 days.")
        #expect(Sut.suggestion(" discuss this?\n\nBest regards,", after: "Could we", cut: true) == " discuss this?")
        #expect(Sut.suggestion(" at 3.5 km. Then we", after: "It is", cut: true) == " at 3.5 km.")
        #expect(Sut.suggestion("re is a way", after: "the ", cut: false) == nil)
        #expect(Sut.suggestion(" to to to to", after: "happy to", cut: false) == nil)
        #expect(Sut.suggestion("long", after: "a", cut: true) == nil)
        for empty in ["", "\n", "   ", "?!"] { #expect(Sut.suggestion(empty, after: "Could we", cut: false) == nil) }
    }

    @Test("⇥ takes a word at a time; typing on keeps what still fits")
    func using() {
        var (word, rest) = Sut.nextWord(of: " payment to Friday.")
        #expect(word == " payment" && rest == " to Friday.")
        (word, rest) = Sut.nextWord(of: " Friday.")
        #expect(word == " Friday." && rest == nil)
        #expect(Sut.rest(of: " payment", typed: " ") == "payment")
        #expect(Sut.rest(of: "payment", typed: "pay") == "ment")
        #expect(Sut.rest(of: "payment", typed: "x") == nil)
        #expect(Sut.rest(of: "t", typed: "t") == nil)
        #expect(Sut.rest(of: "t", typed: "") == nil)
    }

    @Test("Only what fits by the field's edge is offered")
    func fitting() {
        let measure = { (text: String) in Double(text.count) }
        #expect(Sut.fitting(" one two three", width: 100, measure: measure) == " one two three")
        #expect(Sut.fitting(" one two three", width: 9, measure: measure) == " one two")
        #expect(Sut.fitting(" one", width: 2, measure: measure) == nil)
    }

    @Test("The model is asked to carry on the text as it is, at the size it's already loaded with")
    func body() throws {
        let body = OllamaProvider.completionBody("Could we", model: "qwen3.5:9b")
        #expect(body["prompt"] as? String == "Could we" && body["raw"] as? Bool == true)
        #expect((body["options"] as? [String: Any])?["num_ctx"] as? Int == OllamaProvider.contextTokens)
        #expect(OllamaProvider.completionBody("Could we", model: "gemma4:e4b-mlx")["prompt"] as? String == "<bos>Could we")
    }
}
