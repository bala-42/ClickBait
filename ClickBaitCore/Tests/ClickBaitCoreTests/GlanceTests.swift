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
        let size = CGSize(width: 320, height: 400)
        for x in stride(from: 0.0, through: 1460, by: 20) {
            let icon = CGRect(x: x, y: 6, width: 50, height: 50)
            for full in [320.0, 692] {
                let small = GlanceLayout.place(size, list: 320, full: full, at: icon, .above, on: screen)
                #expect(small.frame.minY == 68 && screen.contains(small.frame))
                // Grown, the list stays exactly where it was.
                let grown = GlanceLayout.place(CGSize(width: full, height: 400), list: 320, full: full, at: icon, .above, on: screen)
                #expect(screen.contains(grown.frame) && grown.flipped == small.flipped)
                #expect(small.flipped ? grown.frame.maxX == small.frame.maxX : grown.frame.minX == small.frame.minX, "\(x)")
            }
        }
    }

    @Test func besideAFileOnTheSideWithRoom() {
        let size = CGSize(width: 320, height: 400)
        let left = GlanceLayout.place(size, list: 320, full: 692, at: CGRect(x: 200, y: 600, width: 48, height: 32), .beside, on: screen)
        #expect(!left.flipped && left.frame.minX == 260 && left.frame.maxY == 632)
        let right = GlanceLayout.place(size, list: 320, full: 692, at: CGRect(x: 1300, y: 600, width: 48, height: 32), .beside, on: screen)
        #expect(right.flipped && right.frame.maxX == 1288)
        #expect(screen.contains(GlanceLayout.place(size, list: 320, full: 692, at: CGRect(x: 1300, y: 4, width: 48, height: 32), .beside, on: screen).frame))
    }

    @Test func staysOnTheWayToThePaper() {
        let icon = CGRect(x: 700, y: 6, width: 50, height: 50), paper = CGRect(x: 565, y: 90, width: 320, height: 400)
        for y in stride(from: 20.0, through: 300, by: 5) { #expect(GlanceLayout.keeps(CGPoint(x: 725, y: y), anchor: icon, paper: paper), "\(y)") }
        #expect(!GlanceLayout.keeps(CGPoint(x: 400, y: 30), anchor: icon, paper: paper) && !GlanceLayout.keeps(CGPoint(x: 725, y: 700), anchor: icon, paper: paper))
    }
}
