import Testing
@testable import ClickBaitCore

struct BrainTests {
    @Test func recommendsTheLargestComfortableBrainButNeverAboveStandard() {
        #expect(Brain.recommended(macMemoryGB: 8) == .light)
        #expect(Brain.recommended(macMemoryGB: 12) == .light)
        #expect(Brain.recommended(macMemoryGB: 16) == .standard)
        #expect(Brain.recommended(macMemoryGB: 24) == .standard)
        #expect(Brain.recommended(macMemoryGB: 64) == .standard)
    }

    @Test func ranksSmallestFirst() {
        #expect(Brain.allCases == [.light, .standard, .big, .galaxy])
    }

    @Test func knowsTheModelsUnderTheirOldNames() {
        #expect(Brain.matching(model: "gemma4:e4b") == .standard)
        #expect(Brain.matching(model: " gemma4:e4b-mlx ") == .standard)
        #expect(Brain.matching(model: "qwen3.5:9b") == .big)
        #expect(Brain.matching(model: "llava") == nil)
        #expect(Brain.standard.isInstalled(in: ["gemma4:e4b", "qwen3.5:9b"]))
        #expect(!Brain.galaxy.isInstalled(in: ["gemma4:e4b"]))
    }

    @Test func picturesGoToBigWhenItsInstalled() {
        #expect(Brain.forPictures(chosen: "gemma4:e4b-mlx", installed: ["gemma4:e4b-mlx", "qwen3.5:9b"]) == "qwen3.5:9b")
        #expect(Brain.forPictures(chosen: "gemma4:e4b-mlx", installed: ["gemma4:e4b-mlx"]) == "gemma4:e4b-mlx")
        #expect(Brain.forPictures(chosen: "llava", installed: []) == "llava")
    }

    @Test func saysWhenABrainIsTooBigForThisMac() {
        #expect(Brain.galaxy.fitNote(macMemoryGB: 24) == "fits in this mac's 24 GB of memory, but leaves only ~13 GB for everything else")
        #expect(Brain.galaxy.fitNote(macMemoryGB: 8) == "needs a mac with 32 GB of memory · too big for this one")
        #expect(Brain.big.fitNote(macMemoryGB: 8) == "needs a mac with 16 GB of memory · too big for this one")
        #expect(Brain.standard.fitNote(macMemoryGB: 24) == nil)
    }
}
