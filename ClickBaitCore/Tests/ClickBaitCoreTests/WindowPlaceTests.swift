import Testing
@testable import ClickBaitCore

struct WindowPlaceTests {
    /// A second display left of the main one, a width that divides by neither two nor three.
    let area = Rect(x: -1441, y: 25, width: 1441, height: 875)

    @Test func everyGridFillsTheScreenWithoutGapsOrOverlaps() {
        for rows in [false, true] {
            for (grid, count) in [(WindowGrid.thirds, 3), (.quarters, 4), (.sixths, 6)] {
                let frames = grid.places(rows: rows).map { $0.frame(in: area) }
                #expect(frames.count == count)
                #expect(frames.reduce(0) { $0 + $1.width * $1.height } == area.width * area.height, "\(grid)")
                #expect(frames.allSatisfy { $0.minX >= area.minX && $0.maxX <= area.maxX && $0.minY >= area.minY && $0.maxY <= area.maxY })
                #expect(frames.allSatisfy { $0.x == $0.x.rounded() && $0.width == $0.width.rounded() })
            }
        }
    }

    @Test func halvesAndTheWholeScreen() {
        let frames = Dictionary(uniqueKeysWithValues: WindowGrid.halves.places(rows: false).map { ($0.title, $0.frame(in: area)) })
        #expect(frames["Whole screen"] == area)
        #expect(frames["Left half"]?.maxX == frames["Right half"]?.minX && frames["Right half"]?.maxX == 0)
        #expect(frames["Top half"]?.maxY == frames["Bottom half"]?.minY)
    }

    @Test func thirdsAndSixthsGoAcrossOrDown() {
        #expect(WindowGrid.thirds.places(rows: false).map(\.title) == ["Left third", "Middle third", "Right third"])
        #expect(WindowGrid.thirds.places(rows: true).map(\.title) == ["Top third", "Middle third", "Bottom third"])
        #expect(WindowGrid.sixths.places(rows: false).map(\.title).prefix(2) == ["Top left sixth", "Top middle sixth"])
        #expect(WindowGrid.sixths.places(rows: true).map(\.title).suffix(2) == ["Bottom left sixth", "Bottom right sixth"])
    }

    @Test func aThirdAndTwoThirdsShareTheWholeScreen() {
        for (split, across, down) in [(WindowSplit.smallFirst, ["Left third", "Right two-thirds"], ["Top third", "Bottom two-thirds"]),
                                      (.bigFirst, ["Left two-thirds", "Right third"], ["Top two-thirds", "Bottom third"])] {
            for rows in [false, true] {
                let places = WindowGrid.thirds.places(rows: rows, split: split), frames = places.map { $0.frame(in: area) }
                #expect(places.map(\.title) == (rows ? down : across))
                #expect(frames.reduce(0) { $0 + $1.width * $1.height } == area.width * area.height)
                #expect(rows ? frames[0].maxY == frames[1].minY : frames[0].maxX == frames[1].minX)
                #expect(places.allSatisfy { $0.zone == $0.part })
            }
        }
    }

    @Test func everySpotOnThePictureIsOnePlace() {
        for grid in WindowGrid.allCases {
            for rows in [false, true] {
                let area = grid.places(rows: rows).reduce(0) { $0 + $1.zone.width * $1.zone.height }
                #expect(abs(area - 1) < 0.0001, "\(grid)")
            }
        }
    }
}
