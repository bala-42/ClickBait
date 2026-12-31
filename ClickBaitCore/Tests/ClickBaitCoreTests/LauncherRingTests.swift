import Testing
@testable import ClickBaitCore

@Suite("The launcher")
struct LauncherRingTests {
    @Test("The segment under the pointer") func spots() {
        #expect(LauncherRing.spot(x: 0, y: 0, of: 8) == .middle && LauncherRing.spot(x: 0, y: 80, of: 8) == .segment(0))
        #expect(LauncherRing.spot(x: 80, y: 0, of: 8) == .segment(2) && LauncherRing.spot(x: -80, y: 1, of: 8) == .segment(6))
        #expect(LauncherRing.spot(x: -5, y: 80, of: 8) == .segment(0) && LauncherRing.spot(x: 300, y: 0, of: 8) == .outside)
        #expect(LauncherRing.spot(x: 5, y: -80, of: 1) == .segment(0))
    }

    @Test("Icons fit however many there are, and the ring stays on screen") func sizes() {
        for count in 1...LauncherRing.most + 1 {
            #expect((LauncherRing.inner(count) + LauncherRing.thickness / 2) * 2 * .pi / Double(count) >= 51.9)
            let middle = LauncherRing.place(x: 0, y: 900, of: count, on: Rect(x: 0, y: 0, width: 1440, height: 900))
            #expect(count == 1 || (0..<count).allSatisfy { LauncherRing.paper($0) != LauncherRing.paper(($0 + 1) % count) })
            #expect(middle.x - LauncherRing.outer(count) >= 0 && middle.y + LauncherRing.outer(count) <= 900)
        }
    }

    @Test("The companion turns the short way") func turning() {
        #expect(LauncherRing.turn(from: 350, to: 10) == 370 && LauncherRing.turn(from: 370, to: 350) == 350 && LauncherRing.turn(from: -35, to: 180) == -180)
    }

    @Test("Names as people say them", arguments: [("Google Chrome", "Chrome"), ("Visual Studio Code", "VSC"), ("Microsoft Word", "Word"), ("Adobe Photoshop 2026", "Photoshop"),
        ("Bluetooth File Exchange", "BFE"), ("Final Cut Pro", "Final Cut Pro"), ("System Settings", "System Settings"), ("Notes", "Notes"), ("Google", "Google"), ("1Password 7", "1Password")])
    func names(name: String, said: String) { #expect(LauncherRing.short(name) == said) }

    @Test("A segment dragged round the ring") func held() {
        #expect(LauncherRing.held(x: 90, y: 0, of: 4) == 1 && LauncherRing.held(x: 0, y: -300, of: 4) == 2 && LauncherRing.held(x: 5, y: 5, of: 4) == nil)
        // Round past the top one, which stays: from one side of it to the other.
        #expect(LauncherRing.held(x: -5, y: 90, of: 4) == 3 && LauncherRing.held(x: 5, y: 90, of: 4) == 1 && LauncherRing.held(x: 90, y: 0, of: 1) == nil)
        #expect(LauncherRing.moving("a", to: 3, in: ["a", "b", "c"]) == ["b", "c", "a"] && LauncherRing.moving("c", to: 1, in: ["a", "b", "c"]) == ["c", "a", "b"])
        #expect(LauncherRing.moving("a", to: 9, in: ["a", "b"]) == ["b", "a"] && LauncherRing.moving("x", to: 1, in: ["a"]) == ["a"])
    }

    @Test("Each app once, no more than fit") func adding() {
        #expect(LauncherRing.adding(["b", "a", "c"], to: ["a"]) == ["a", "b", "c"])
        #expect(LauncherRing.adding((0..<20).map(String.init), to: []).count == LauncherRing.most)
    }

    @Test("Something dragged onto the notch's handle") func handle() {
        let handle = Rect(x: 600, y: 884, width: 140, height: 16)
        #expect(NotchPanel.takesDrag(Point(x: 670, y: 890), handle: handle) && NotchPanel.takesDrag(Point(x: 590, y: 900), handle: handle))
        #expect(!NotchPanel.takesDrag(Point(x: 670, y: 860), handle: handle) && !NotchPanel.takesDrag(Point(x: 500, y: 890), handle: handle))
    }

    @Test("⌃⇧ alone opens it; a shortcut that begins with it doesn't") func keys() {
        var keys = ChordDetector()
        #expect(keys.modifiersChanged(to: .control) == [] && keys.modifiersChanged(to: [.control, .shift]) == [.launchPressed])
        #expect(keys.modifiersChanged(to: .control) == [.launchReleased] && keys.modifiersChanged(to: []) == [])
        _ = keys.modifiersChanged(to: [.control, .shift])
        #expect(keys.isHolding && keys.keyPressed() == [.launchCancelled] && keys.modifiersChanged(to: []) == [])
        _ = keys.modifiersChanged(to: [.control, .shift])
        #expect(keys.modifiersChanged(to: [.control, .shift, .command]) == [.launchCancelled])
        // Letting go of another shortcut's keys one by one isn't ⌃⇧.
        #expect(keys.modifiersChanged(to: [.control, .shift]) == [])
        #expect(keys.modifiersChanged(to: []) == [] && keys.modifiersChanged(to: [.control, .shift]) == [.launchPressed])
        #expect(keys.reconcile(live: []) == [.launchCancelled])
    }
}
