import Foundation

/// The notch's timer (user's ask, 2026-11-02): a countdown set on a ruler of
/// minutes, Pomodoro (25 minutes of work, 5 of rest, a long 15 after every fourth), and a
/// stopwatch. The arithmetic only; the app runs the clock.
public enum NotchTimer {
    public enum Mode: String, CaseIterable, Sendable { case timer, pomodoro, stopwatch }

    /// The ruler runs from 1 minute to 3 hours.
    public static let minutes = 1...180

    /// A ruler label: "1", "5" … "55", then "1h00", "1h05" … (every fifth minute, and the first).
    public static func label(forMinute minute: Int) -> String? {
        guard minute == 1 || minute % 5 == 0 else { return nil }
        return minute < 60 ? "\(minute)" : "\(minute / 60)h\(String(format: "%02d", minute % 60))"
    }

    /// The readout: "15:00", "4:05", and with hours "1:02:00".
    public static func readout(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.up)))
        let hours = total / 3600, minutes = total % 3600 / 60, secs = total % 60
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, secs) : String(format: "%d:%02d", minutes, secs)
    }

    /// The stopwatch's readout, to the millisecond (user's ask, 2026-11-02): "0:07.042",
    /// "1:02:03.500". Cut, not rounded, so it never shows a time not yet reached.
    public static func preciseReadout(_ seconds: TimeInterval) -> String {
        let millis = max(0, Int((seconds * 1000).rounded(.down)))
        let total = millis / 1000, hours = total / 3600, minutes = total % 3600 / 60, secs = total % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d.%03d", hours, minutes, secs, millis % 1000)
            : String(format: "%d:%02d.%03d", minutes, secs, millis % 1000)
    }

    /// A time circuit's eleven digits: the split's number, hours, minutes, seconds and thousandths, cut like the readout.
    public static func circuit(split: Int, _ seconds: TimeInterval) -> [Character] {
        let millis = max(0, Int((seconds * 1000).rounded(.down))), total = millis / 1000
        return Array(String(format: "%02d%02d%02d%02d%03d", split % 100, total / 3600 % 100, total % 3600 / 60, total % 60, millis % 1000))
    }

    /// The flip clock's six flaps, hours to seconds: "001234".
    public static func flaps(_ seconds: TimeInterval) -> [String] {
        let total = max(0, Int(seconds.rounded(.up)))
        return String(format: "%02d%02d%02d", total / 3600, total % 3600 / 60, total % 60).map(String.init)
    }

    /// A countdown clicks only for its last ten seconds (user's ask, 2026-12-30).
    public static func ticks(at seconds: Int) -> Bool { (1...10).contains(seconds) }

    public enum Phase: Equatable, Sendable { case work, shortBreak, longBreak }

    /// Pomodoro's phases in order: work, break, work, break, work, break, work, long break.
    public static func pomodoroPhase(after completed: Int) -> Phase {
        guard completed % 2 == 1 else { return .work }
        return completed % 8 == 7 ? .longBreak : .shortBreak
    }

    public static func length(of phase: Phase) -> TimeInterval {
        switch phase {
        case .work: 25 * 60
        case .shortBreak: 5 * 60
        case .longBreak: 15 * 60
        }
    }
}
