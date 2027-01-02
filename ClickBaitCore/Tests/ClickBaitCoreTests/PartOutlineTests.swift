import Foundation
import Testing
@testable import ClickBaitCore

struct PartOutlineTests {
    @Test func directionsUseScreenAxes() {
        // Direction 4 of 16 is straight up (y up), 12 straight down.
        var radii = [Double](repeating: 5, count: PartOutline.directions)
        radii[4] = 9
        let outline = PartOutline(radii: radii)
        #expect(outline.radius(toward: 0, 1) == 9)
        #expect(outline.radius(toward: 0, -1) == 5)
        #expect(abs(outline.radius(toward: cos(.pi * 7 / 16), sin(.pi * 7 / 16)) - 7) < 0.001)  // halfway to "up"
    }
}
