import Testing
@testable import ClickBaitCore

struct WindowSwitchTests {
    @Test func itsKeyIsCommandTab() {
        #expect(WindowSwitch.opens(command: true, option: false, control: false))
        #expect(!WindowSwitch.opens(command: false, option: true, control: false))  // ⌥⇥ is the app's again
        #expect(!WindowSwitch.opens(command: true, option: true, control: false) && !WindowSwitch.opens(command: true, option: false, control: true))
    }

    @Test func picksAndMoves() {
        let windows = [
            WindowSwitch.Window(id: 1, pid: 10, layer: 0, width: 800, height: 600, title: "Notes"),
            WindowSwitch.Window(id: 2, pid: 99, layer: 0, width: 800, height: 600, title: "ClickBait"),  // own
            WindowSwitch.Window(id: 3, pid: 11, layer: 25, width: 800, height: 30, title: "menu"),  // not a window layer
            WindowSwitch.Window(id: 4, pid: 12, layer: 0, width: 40, height: 40, title: "dot"),  // tiny
            WindowSwitch.Window(id: 5, pid: 13, layer: 0, width: 1200, height: 800, title: "Safari"),
        ]
        #expect(WindowSwitch.eligible(windows, own: 99).map(\.id) == [1, 5])
        #expect(WindowSwitch.first(count: 3, backwards: false) == 1 && WindowSwitch.first(count: 3, backwards: true) == 2)
        #expect(WindowSwitch.first(count: 1, backwards: false) == 0)
        #expect(WindowSwitch.step(2, count: 3, backwards: false) == 0 && WindowSwitch.step(0, count: 3, backwards: true) == 2)
    }

    @Test("A browser's window is found by name and place, though others share one of them")
    func match() {
        let half = Rect(x: 0, y: 717, width: 1280, height: 686), full = Rect(x: 0, y: 88, width: 2560, height: 1352)
        let windows = [WindowSwitch.Placed(id: 1, title: "WhatsApp", frame: half), .init(id: 2, title: "Green Light - YouTube", frame: half),
                       .init(id: 3, title: "WhatsApp", frame: full), .init(id: 4, title: "Mail", frame: full)]
        func found(_ title: String, _ frame: Rect) -> String? { WindowSwitch.match(title: title, frame: frame, among: windows).map { "\($0.window.id) \($0.sure)" } }
        #expect(found("WhatsApp", full) == "3 true")
        #expect(found("Green Light - YouTube", half) == "2 true")
        #expect(found("Green Light - YouTube", full) == "2 false")  // moved meanwhile
        #expect(found("New name", half) == nil && WindowSwitch.match(title: "a", frame: half, among: []) == nil)
        #expect(WindowSwitch.match(title: "New name", frame: half, among: [windows[1]])?.window.id == 2)
    }
}
