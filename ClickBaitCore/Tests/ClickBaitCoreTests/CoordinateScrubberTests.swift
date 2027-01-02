import Foundation
import Testing
@testable import ClickBaitCore

struct CoordinateScrubberTests {
    @Test func takesAListOfPositionsOutOfTheText() {
        // Real qwen2.5vl:7b reply text (the visual pathway image).
        let text = #"This image shows a cross-section of the brain, highlighting the optic chiasm and optic nerves. The optic nerves carry visual information. Parts: {"x": 400, "y": 200, "label": "Optic Chiasm"}, {"x": 300, "y": 500, "label": "Optic Nerve"}, {"x": 600, "y": 500, "label": "Optic Nerve"}."#
        let clean = CoordinateScrubber.scrub(text)
        #expect(clean == "This image shows a cross-section of the brain, highlighting the optic chiasm and optic nerves. The optic nerves carry visual information.")
    }

    @Test func removesInlinePositionsButKeepsOtherNumbers() {
        #expect(CoordinateScrubber.scrub("The liver (x: 640, y: 420) filters blood.") == "The liver filters blood.")
        #expect(CoordinateScrubber.scrub("The heart (320, 410) pumps blood.") == "The heart pumps blood.")
        #expect(CoordinateScrubber.scrub("It was built between 1990, 2000 and later.") == "It was built between 1990, 2000 and later.")
        #expect(CoordinateScrubber.scrub("Ohm's law: V = I × R, with R in ohms.") == "Ohm's law: V = I × R, with R in ohms.")
    }

    @Test func streamingTextStopsBeforeAHalfWrittenList() {
        #expect(CoordinateScrubber.partial(#"The optic chiasm. Parts: {"x": 40"#) == "The optic chiasm.")
    }
}
