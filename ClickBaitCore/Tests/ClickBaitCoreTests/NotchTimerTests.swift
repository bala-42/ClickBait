import Testing
@testable import ClickBaitCore

struct NotchTimerTests {
    @Test func rulerLabels() {
        #expect(NotchTimer.label(forMinute: 1) == "1")
        #expect(NotchTimer.label(forMinute: 15) == "15")
        #expect(NotchTimer.label(forMinute: 7) == nil)
        #expect(NotchTimer.label(forMinute: 60) == "1h00")
        #expect(NotchTimer.label(forMinute: 65) == "1h05")
    }

    @Test func readouts() {
        #expect(NotchTimer.readout(15 * 60) == "15:00")
        #expect(NotchTimer.readout(62 * 60) == "1:02:00")
        #expect(NotchTimer.readout(4.2) == "0:05")
        #expect(NotchTimer.readout(-3) == "0:00")
    }

    @Test func pomodoroCycle() {
        let phases = (0..<8).map(NotchTimer.pomodoroPhase(after:))
        #expect(phases == [.work, .shortBreak, .work, .shortBreak, .work, .shortBreak, .work, .longBreak])
        #expect(NotchTimer.length(of: .work) == 1500)
    }

    @Test func aCircuitsDigits() {
        #expect(String(NotchTimer.circuit(split: 4, 3723.5009)) == "04010203500")
        #expect(String(NotchTimer.circuit(split: 0, -1)) == "00000000000")
        #expect(String(NotchTimer.circuit(split: 104, 360_000)) == "04000000000")  // rolls over, never wider
    }

    @Test func preciseReadout() {
        #expect(NotchTimer.preciseReadout(0) == "0:00.000")
        #expect(NotchTimer.preciseReadout(7.0429) == "0:07.042")
        #expect(NotchTimer.preciseReadout(3723.5) == "1:02:03.500")
        #expect(NotchTimer.preciseReadout(59.9999) == "0:59.999")
    }

    @Test func theFlipClockShowsHoursToSeconds() {
        #expect(NotchTimer.flaps(754).joined() == "001234")
        #expect(NotchTimer.flaps(3 * 3600).joined() == "030000")
        #expect(NotchTimer.flaps(0.2).joined() == "000001" && NotchTimer.flaps(-1).joined() == "000000")
    }

    @Test func onlyTheLastTenSecondsTick() {
        #expect((0...180).filter(NotchTimer.ticks) == Array(1...10))
    }
}
