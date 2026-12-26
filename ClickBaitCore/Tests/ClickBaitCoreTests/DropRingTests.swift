import Foundation
import Testing
@testable import ClickBaitCore

struct DropRingTests {
    /// Six for a plain file: Ask 0°, Shelf 60°, Copy 120°, Move to 180°, Zip 240°, AirDrop 300°.
    private let file = DropRing.options(for: [.other])

    private func at(_ degrees: Double, _ reach: Double, _ options: [DropRing.Option], open: DropRing.Option? = nil, choices: Int = 0) -> DropRing.Target? {
        DropRing.target(x: sin(degrees * .pi / 180) * reach, y: cos(degrees * .pi / 180) * reach, options: options, open: open, choices: choices)
    }

    @Test func asManySegmentsAsActionsThatSuit() {
        #expect(file == [.ask, .shelf, .copy, .moveTo, .zip, .airDrop])
        #expect(DropRing.options(for: [.image]) == DropRing.Option.allCases)
        #expect(DropRing.options(for: [.text]) == [.ask, .shelf, .copy, .moveTo, .airDrop])
        #expect(DropRing.options(for: []) == file && !DropRing.options(for: [.image, .video]).contains(.convert))
        #expect(DropRing.Kind.of("/a/B.PDF", archives: ["zip"]) == .pdf && DropRing.Kind.of("/a/b.zip", archives: ["zip"]) == .archive)
    }

    @Test func eachOptionIsWhereItsDrawn() {
        for kinds in [[DropRing.Kind.other], [.image], [.pdf], [.text], [.archive]] {
            let options = DropRing.options(for: kinds)
            for option in options { #expect(at(DropRing.degrees(option, in: options), DropRing.bubbles, options) == .option(option)) }
        }
        #expect(at(0, 0, file) == .option(.shelf) && at(355, 100, file) == .option(.ask))
        #expect(at(0, 230, file) == nil && at(0, 150, file) == nil)
    }

    @Test func choicesOpenOutsideTheirOption() {
        for index in 0..<4 {
            #expect(at(DropRing.degrees(.moveTo, in: file, choice: index, of: 4), 180, file, open: .moveTo, choices: 4) == .choice(.moveTo, index))
        }
        #expect(at(0, 180, file, open: .moveTo, choices: 4) == .option(.moveTo))
    }

    @Test func shrinkOffersTheSizesThatMakeItSmaller() {
        #expect(DropRing.sizes(for: [.image], largest: 6_200_000) == [1, 2, 5] && DropRing.sizes(for: [.video], largest: nil) == [1, 2, 5, 10])
        #expect(DropRing.sizes(for: [.image], largest: 900_000).isEmpty && DropRing.sizes(for: [.pdf], largest: 50_000_000).isEmpty)
    }

    @Test func staysOnScreen() {
        let screen = Rect(x: 0, y: 0, width: 1512, height: 982)
        #expect(DropRing.place(x: 700, y: 500, on: screen) == Point(x: 700, y: 500))
        #expect(DropRing.place(x: 2, y: 980, on: screen) == Point(x: 227, y: 755))
    }
}

struct FirmShakeTests {
    @Test func aDragNeedsAFirmerShake() {
        var soft = ShakeDetector(leg: DropRing.shakeLeg), firm = soft
        #expect(![0, 20, 0, 20, 0].enumerated().contains { soft.add(x: $1, at: Double($0) * 0.05) })
        #expect([0, 40, 0, 40, 0].enumerated().contains { firm.add(x: $1, at: Double($0) * 0.05) })
    }
}
