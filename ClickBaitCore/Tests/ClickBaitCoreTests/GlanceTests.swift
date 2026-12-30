import CoreGraphics
import Testing
@testable import ClickBaitCore

struct GlanceTests {
    @Test func onlyCommandByItselfHeld() {
        var trigger = GlanceTrigger()
        #expect(!trigger.looks(inFinder: false, isOpen: false, rested: 9, at: 9))
        trigger.modifiers(command: true, others: false, at: 10)
        #expect(!trigger.looks(inFinder: false, isOpen: false, rested: 1, at: 10.1))
        #expect(trigger.looks(inFinder: false, isOpen: false, rested: 0.1, at: 10.25))
        #expect(!trigger.looks(inFinder: true, isOpen: false, rested: 0.3, at: 10.4) && trigger.looks(inFinder: true, isOpen: false, rested: 0.5, at: 10.6))
        #expect(trigger.looks(inFinder: true, isOpen: true, rested: 0.2, at: 10.6))
        trigger.used()  // ⌘C, or a ⌘-click
        #expect(!trigger.looks(inFinder: false, isOpen: false, rested: 5, at: 20))
        trigger.modifiers(command: true, others: false, at: 21)
        #expect(!trigger.isHeld)  // spent until it's let go
        trigger.modifiers(command: false, others: false, at: 22)
        trigger.modifiers(command: true, others: false, at: 23)
        #expect(trigger.isHeld)
        trigger.modifiers(command: true, others: true, at: 23.1)  // ⌥⌘
        trigger.modifiers(command: true, others: false, at: 23.2)
        #expect(!trigger.isHeld)
    }

    private let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)

    @Test func aboveTheDockAndInsideTheScreen() {
        for x in stride(from: 0.0, through: 1460, by: 20) {
            let icon = CGRect(x: x, y: 6, width: 50, height: 50)
            for width in [320.0, 682] {
                let place = GlanceLayout.place(CGSize(width: width, height: 400), widest: 682, at: icon, .above, on: screen)
                #expect(place.frame.minY == 68 && screen.contains(place.frame) && !place.flipped)
                // Centred over the icon wherever the screen has room for it.
                if icon.midX - width / 2 >= 8, icon.midX + width / 2 <= 1504 { #expect(place.frame.midX == icon.midX, "\(x)") }
            }
        }
    }

    /// Another file's width slides the paper, but the pointer stays on the list.
    @Test func theListStaysUnderThePointer() {
        let icon = CGRect(x: 700, y: 6, width: 50, height: 50), wide = CGSize(width: 682, height: 400), slim = CGSize(width: 462, height: 400)
        let from = GlanceLayout.place(wide, widest: 682, at: icon, .above, on: screen).frame
        for x in stride(from: from.minX + 10, through: from.minX + 282, by: 8) {
            let to = GlanceLayout.place(slim, widest: 682, at: icon, .above, list: 292, pointer: x, from: from, on: screen).frame
            #expect((to.minX + 10...to.minX + 282).contains(x), "\(x)")
        }
        // Well inside it, it's centred as ever; so it is with the pointer on the file.
        #expect(GlanceLayout.place(slim, widest: 682, at: icon, .above, list: 292, pointer: from.minX + 200, from: from, on: screen).frame.midX == icon.midX)
        #expect(GlanceLayout.place(slim, widest: 682, at: icon, .above, list: 292, pointer: from.minX + 500, from: from, on: screen).frame.midX == icon.midX)
    }

    @Test func besideAFileOnTheSideWithRoom() {
        let size = CGSize(width: 682, height: 400)
        let left = GlanceLayout.place(size, widest: 682, at: CGRect(x: 200, y: 600, width: 48, height: 32), .beside, on: screen)
        #expect(!left.flipped && left.frame.minX == 260 && left.frame.maxY == 632)
        let right = GlanceLayout.place(size, widest: 682, at: CGRect(x: 1300, y: 600, width: 48, height: 32), .beside, on: screen)
        #expect(right.flipped && right.frame.maxX == 1288)
        #expect(screen.contains(GlanceLayout.place(size, widest: 682, at: CGRect(x: 1300, y: 4, width: 48, height: 32), .beside, on: screen).frame))
    }

    @Test func staysOnTheWayToThePaper() {
        let icon = CGRect(x: 700, y: 6, width: 50, height: 50), paper = CGRect(x: 565, y: 90, width: 320, height: 400)
        for y in stride(from: 20.0, through: 300, by: 5) { #expect(GlanceLayout.keeps(CGPoint(x: 725, y: y), anchor: icon, paper: paper), "\(y)") }
        #expect(!GlanceLayout.keeps(CGPoint(x: 400, y: 30), anchor: icon, paper: paper) && !GlanceLayout.keeps(CGPoint(x: 725, y: 700), anchor: icon, paper: paper))
    }
}
