import Testing
@testable import ClickBaitCore

struct WindowPlaceTests {
    /// A second display left of the main one, a width that divides by neither two nor three.
    let area = Rect(x: -1441, y: 25, width: 1441, height: 875)

    @Test func everyGridFillsTheScreenWithoutGapsOrOverlaps() {
        for tall in [false, true] {
            for (grid, count) in [(WindowGrid.thirds, 3), (.quarters, 4), (.sixths, 6)] {
                let frames = grid.places(tall: tall).map { $0.frame(in: area) }
                #expect(frames.count == count)
                #expect(frames.reduce(0) { $0 + $1.width * $1.height } == area.width * area.height, "\(grid)")
                #expect(frames.allSatisfy { $0.minX >= area.minX && $0.maxX <= area.maxX && $0.minY >= area.minY && $0.maxY <= area.maxY })
                #expect(frames.allSatisfy { $0.x == $0.x.rounded() && $0.width == $0.width.rounded() })
            }
        }
    }

    @Test func halvesAndTheWholeScreen() {
        let frames = Dictionary(uniqueKeysWithValues: WindowGrid.halves.places(tall: false).map { ($0.title, $0.frame(in: area)) })
        #expect(frames["Whole screen"] == area)
        #expect(frames["Left half"]?.maxX == frames["Right half"]?.minX && frames["Right half"]?.maxX == 0)
        #expect(frames["Top half"]?.maxY == frames["Bottom half"]?.minY)
    }

    @Test func anUprightScreenIsDividedDownwards() {
        #expect(WindowGrid.thirds.places(tall: false).map(\.title) == ["Left third", "Middle third", "Right third"])
        #expect(WindowGrid.thirds.places(tall: true).map(\.title) == ["Top third", "Middle third", "Bottom third"])
        #expect(WindowGrid.sixths.places(tall: false).map(\.title).prefix(2) == ["Top left sixth", "Top middle sixth"])
        #expect(WindowGrid.sixths.places(tall: true).map(\.title).suffix(2) == ["Bottom left sixth", "Bottom right sixth"])
    }

    @Test func everySpotOnThePictureIsOnePlace() {
        for grid in WindowGrid.allCases {
            let area = grid.places(tall: false).reduce(0) { $0 + $1.zone.width * $1.zone.height }
            #expect(abs(area - 1) < 0.0001, "\(grid)")
        }
    }
}
