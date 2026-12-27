import Foundation
import Testing
@testable import ClickBaitCore

struct WebRelevanceTests {
    @Test func dropsOffTopicArticles() {
        let query = "passport renewal fee"
        #expect(!WebRelevance.isRelevant(title: "Gab (social network)", text: "Gab is an American social network…", query: query))
        #expect(!WebRelevance.isRelevant(title: "List of scams", text: "An advance-fee scam asks for a fee…", query: query))
        #expect(WebRelevance.isRelevant(title: "Passport", text: "Renewal fees vary by country.", query: query))
    }

    @Test func longQueriesNeedMostOfTheirWords() {
        let query = "swift async let structured concurrency task group"
        #expect(WebRelevance.isRelevant(title: "Swift concurrency", text: "async let and task groups are structured", query: query))
        #expect(!WebRelevance.isRelevant(title: "Swift (bird)", text: "A swift is a fast bird.", query: query))
    }

    @Test func otherFormsAndTheArticleItselfCount() {
        #expect(WebRelevance.isRelevant(title: "The Ambassadors (Holbein)", text: "A 1533 painting by Hans Holbein.", query: "who painted The Ambassadors 1533"))
        #expect(WebRelevance.isRelevant(title: "In the Mood for Love", text: "A 2000 romance by Wong Kar-wai.", query: "director In the Mood for Love"))
        #expect(!WebRelevance.isRelevant(title: "The Mood", text: "An American band.", query: "director In the Mood for Love"))
    }

    @Test func initialsCountAndAWholeArticleMustOpenOnTheSubject() throws {
        #expect(WebRelevance.isRelevant(title: "United States Air Force Pararescue", text: "Mottos: That Others May Live", query: "USAF Pararescue motto"))
        let url = try #require(URL(string: "https://en.wikipedia.org/wiki/X")), filler = String(repeating: "Tricks of many kinds. ", count: 100)
        let scams = WebDocument(title: "List of scams", url: url, text: filler + "A fake passport renewal fee.", source: .wikipedia)
        #expect(!WebRelevance.isAbout(scams, query: "passport renewal fee"))
        let passport = WebDocument(title: "Passport", url: url, text: "A travel document. " + filler + "Renewal: a fee applies.", source: .wikipedia)
        #expect(WebRelevance.isAbout(passport, query: "passport renewal fee"))
    }

    @Test func anArticlesInfoBoxAndTablesAreRead() {
        let html = "<div>Main menu</div><div id=\"mw-content-text\" class=\"x\"><table><tr><th>Mottos</th><td>That Others May Live<sup id=\"c\" class=\"mw-ref reference\">[4]</sup></td></tr><tr><th>Year</th><td>1992</td></tr></table><p>Pararescue is a career field of the Air Force, trained to recover people.</p><h2 id=\"References\">References</h2><p>Footnote</p></div>"
        let text = HTMLText.article(html) ?? ""
        #expect(text.contains("Mottos That Others May Live") && text.contains("Year 1992") && text.contains("Pararescue is"))
        #expect(!text.contains("Main menu") && !text.contains("Footnote") && !text.contains("[4]"))
        #expect(PassagePicker.wordOverlap("motto", "Mottos That Others May Live") == 1)
    }

    @Test func fillerAloneKeepsEverything() {
        #expect(WebRelevance.isRelevant(title: "x", text: "y", query: "how to"))
    }
}
