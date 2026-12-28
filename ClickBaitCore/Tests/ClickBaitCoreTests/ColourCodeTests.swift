import Testing
@testable import ClickBaitCore

struct ColourCodeTests {
    @Test func writesAColourEveryWay() throws {
        let pink = try #require(ColourCode(" #f49dbb\n"))
        #expect(pink.hex == "#F49DBB" && pink.rgb == "244, 157, 187" && pink.hsl == "339°, 80%, 79%" && pink.cmyk == "0, 36, 23, 4")
        #expect(ColourCode("#abc")?.hex == "#AABBCC")
        let black = try #require(ColourCode("#000000")), white = try #require(ColourCode("#FFF")), blue = try #require(ColourCode("#007FFF"))
        #expect(black.hsl == "0°, 0%, 0%" && black.cmyk == "0, 0, 0, 100")
        #expect(white.hsl == "0°, 0%, 100%" && white.cmyk == "0, 0, 0, 0")
        #expect(blue.hsl == "210°, 100%, 50%" && blue.cmyk == "100, 50, 0, 0")
    }

    @Test(arguments: ["F49DBB", "#F49DB", "#F49DBBFF", "#12 34 5", "#+12345", "see #F49DBB", "#", "", "#１２３"]) func leavesOtherWordsAlone(_ text: String) {
        #expect(ColourCode(text) == nil)
    }
}
