import Foundation
import Testing
@testable import ClickBaitCore

struct DropRingTests {
    /// Five for a plain file: Ask 0°, Shelf 72°, Copy 144°, Move to 216°, AirDrop 288°.
    private let file = DropRing.options(for: .init([.other]))

    private func at(_ degrees: Double, _ reach: Double, _ options: [DropRing.Option], open: DropRing.Option? = nil, choices: Int = 0) -> DropRing.Target? {
        DropRing.target(x: sin(degrees * .pi / 180) * reach, y: cos(degrees * .pi / 180) * reach, options: options, open: open, choices: choices)
    }

    @Test func asManySegmentsAsActionsThatSuit() {
        func options(_ kinds: DropRing.Kind...) -> [DropRing.Option] { DropRing.options(for: .init(kinds)) }
        #expect(file == [.ask, .shelf, .copy, .moveTo, .airDrop] && options() == file)
        #expect(options(.image, .image) == DropRing.Option.allCases.filter { ![.peek, .savePage, .openLink, .openPage].contains($0) })
        #expect(options(.text) == [.ask, .shelf, .copy, .airDrop])
        #expect(!options(.image, .video).contains(.convert))
        // Zip: several, a folder, or an archive to extract; never one file.
        #expect(!options(.image).contains(.zip) && !options(.pdf).contains(.zip) && options(.other, .pdf).contains(.zip) && options(.archive).contains(.zip))
        #expect(options(.archive).contains(.peek) && !options(.archive, .archive).contains(.peek) && !options(.folder).contains(.peek))
        // Nothing to ask about a folder or a song on its own.
        #expect(options(.folder) == [.shelf, .copy, .moveTo, .zip, .airDrop] && options(.wordless) == [.shelf, .copy, .moveTo, .airDrop])
        #expect(options(.folder, .pdf).contains(.ask))
        #expect(DropRing.Kind.of("/a/B.PDF", archives: ["zip"]) == .pdf && DropRing.Kind.of("/a/b.zip", archives: ["zip"]) == .archive)
    }

    @Test func aLinkCanBeSavedOrOpened() {
        #expect(DropRing.options(for: .init([.link])) == [.ask, .shelf, .savePage, .openLink, .copy, .airDrop])
        #expect(DropRing.options(for: .init([.link], extensions: ["webloc"])) == [.ask, .shelf, .savePage, .openLink, .copy, .moveTo, .airDrop])
        #expect(DropRing.options(for: .init([.page], extensions: ["webarchive"])) == [.ask, .shelf, .openPage, .copy, .moveTo, .airDrop])
        #expect(DropRing.options(for: .init([.link, .link])) == [.ask, .shelf, .copy, .airDrop])
        #expect(DropRing.options(for: .init([.link, .link], extensions: ["webloc", "webloc"])).contains(.zip))
    }

    @Test func offersOnlyWhatWouldChangeTheFile() {
        let small = DropRing.Drag([.image], extensions: ["jpg"], largest: 700_000), big = DropRing.Drag([.image], extensions: ["png"], largest: 6_200_000)
        #expect(!DropRing.options(for: small).contains(.shrink) && DropRing.options(for: big).contains(.shrink))
        #expect(DropRing.formats(for: small) == [.png, .pdf] && DropRing.formats(for: big) == [.jpeg, .pdf])
        #expect(DropRing.formats(for: .init([.image, .image], extensions: ["jpg", "png"])) == [.jpeg, .png, .pdf])
    }

    @Test func eachOptionIsWhereItsDrawn() {
        for kinds in [[DropRing.Kind.other], [.image], [.pdf], [.text], [.archive], [.folder], [.image, .image]] {
            let options = DropRing.options(for: .init(kinds))
            for option in options { #expect(at(DropRing.degrees(option, in: options), DropRing.bubbles(options.count), options) == .option(option)) }
        }
        #expect(at(0, 0, file) == .option(.shelf) && at(355, 100, file) == .option(.ask))
        #expect(at(0, 230, file) == nil && at(0, 125, file) == nil)
    }

    @Test func choicesOpenOutsideTheirOption() {
        for index in 0..<4 {
            #expect(at(DropRing.degrees(.moveTo, in: file, choice: index, of: 4), DropRing.choices(file.count), file, open: .moveTo, choices: 4) == .choice(.moveTo, index))
        }
        // Out of the ring anywhere else is letting go of it all.
        #expect(at(0, 180, file, open: .moveTo, choices: 4) == nil)
    }

    @Test func shrinkOffersTheSizesThatMakeItSmaller() {
        #expect(DropRing.sizes(for: .init([.image], largest: 6_200_000)) == [1, 2, 5] && DropRing.sizes(for: .init([.video])) == [1, 2, 5, 10])
        #expect(DropRing.sizes(for: .init([.image], largest: 900_000)).isEmpty && DropRing.sizes(for: .init([.pdf], largest: 50_000_000)).isEmpty)
        // The four nearest under the file's own size.
        #expect(DropRing.sizes(for: .init([.video], largest: 30_000_000)) == [5, 10, 20, 25] && DropRing.sizes(for: .init([.video], largest: 2_000_000_000)) == [20, 25, 50, 100])
    }

    @Test func fewerCirclesMakeASmallerRing() {
        #expect((4...8).map(DropRing.bubbles) == [76, 83, 90, 97, 104] && DropRing.bubbles(9) == 104 && DropRing.bubbles(3) == 76)
        // Neighbours, 60 wide and grown with their ring to 78, never touch.
        for count in 4...8 { #expect(2 * DropRing.bubbles(count) * sin(.pi / Double(count)) > 69) }
    }

    @Test func staysOnScreen() {
        let screen = Rect(x: 0, y: 0, width: 1512, height: 982)
        #expect(DropRing.place(x: 700, y: 500, on: screen) == Point(x: 700, y: 500))
        #expect(DropRing.place(x: 2, y: 980, on: screen) == Point(x: 227, y: 755))
    }
}

struct FirmShakeTests {
    @Test func aDragNeedsAFirmerShake() {
        var soft = DropRing.shake, firm = soft, slow = soft, crawl = soft
        #expect(![0, 14, 0, 14, 0].enumerated().contains { soft.add(x: $1, at: Double($0) * 0.05) })
        #expect([0, 40, 0, 40, 0].enumerated().contains { firm.add(x: $1, at: Double($0) * 0.05) })
        #expect([0, 40, 0, 40, 0].enumerated().contains { slow.add(x: $1, at: Double($0) * 0.3) })
        #expect(![0, 40, 0, 40, 0].enumerated().contains { crawl.add(x: $1, at: Double($0) * 0.5) })
    }
}
