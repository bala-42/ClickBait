import Testing
@testable import ClickBaitCore

struct SourcePageTests {
    @Test func keepsTheOpeningAndWhatIsRoundTheDraggedThing() {
        #expect(SourcePage.excerpt(["Deckhand", "a notch app"], around: 1) == "Deckhand\na notch app")
        let parts = ["Title"] + (0..<400).map { "line \($0) of a long page" }
        let far = SourcePage.excerpt(parts, around: 300, limit: 2_000)
        #expect(far.hasPrefix("Title") && far.contains("line 299 ") && far.contains("line 310 ") && !far.contains("line 150 ") && far.count < 2_010)
        #expect(SourcePage.excerpt(parts, around: 2, limit: 2_000) == SourcePage.excerpt(parts, around: nil, limit: 2_000))
    }

    @Test func saysWhereItIsFrom() {
        let page = SourcePage(app: "Google Chrome", title: "bala/deckhand", address: "https://github.com/bala/deckhand", text: "A notch app")
        #expect(page.block.hasPrefix("What \"bala/deckhand\" (https://github.com/bala/deckhand) in Google Chrome says") && page.block.hasSuffix("A notch app"))
    }
}
