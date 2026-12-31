import AppKit
import ClickBaitCore
import Foundation
import Observation

/// The timer bubble's clock (user's ask, 2026-11-02): a countdown set on the
/// ruler, Pomodoro, or a stopwatch. Runs while the notch is closed; says so when it ends.
@MainActor @Observable
final class NotchTimerClock {
    static let shared = NotchTimerClock()

    var mode: NotchTimer.Mode = .timer
    /// The ruler's minute (the countdown's length).
    var minutes = 15 { didSet { length = nil } }
    /// A length no whole minute has, asked for in words ("timer 3:30"); the ruler takes it back.
    var length: TimeInterval?
    private(set) var running = false { didSet { if running != oldValue { onRunning?() } } }
    /// Told when it starts and stops (set by the notch).
    @ObservationIgnored var onRunning: (() -> Void)?
    /// Counting down; the stopwatch keeps its page open to be read.
    var counting: Bool { running && mode != .stopwatch }
    /// When a running countdown ends; nil for the stopwatch.
    private(set) var endsAt: Date?
    /// A countdown's time left while paused.
    private(set) var leftWhenPaused: TimeInterval?
    /// The stopwatch: when it started (running; the Mac's uptime, which never jumps with the
    /// clock, to the sub-millisecond) and what it had before.
    private(set) var startedAt: TimeInterval?
    private(set) var elapsedBefore: TimeInterval = 0
    /// The stopwatch's finished splits, each its own length (user's ask, 2026-12-31).
    private(set) var splits: [TimeInterval] = []
    /// Pomodoro: phases finished so far, and the one running or next.
    private(set) var pomodorosDone = 0
    var phase: NotchTimer.Phase { NotchTimer.pomodoroPhase(after: pomodorosDone) }

    /// Said when a countdown or a Pomodoro phase ends ("timer's done ✓", "time for a break"),
    /// with how it should sound.
    @ObservationIgnored var onFinish: ((String, Alarm) -> Void)?

    /// The countdown ends (the ruby notch); a work session ends (pleasant: time for a break);
    /// a break ends (striking: back to work) — user's ask, 2026-11-02.
    enum Alarm { case timer, pleasant, striking }
    @ObservationIgnored private var ticker: Task<Void, Never>?
    /// The timer's alarm is ringing: the page shows Stop (set by the notch).
    var ringing = false
    /// Stops the ringing alarm (set by the notch).
    @ObservationIgnored var onStopAlarm: (() -> Void)?

    private init() {}

    /// What the readout shows at `now`.
    func shown(at now: Date) -> TimeInterval {
        switch mode {
        case .stopwatch:
            return elapsedBefore + (startedAt.map { ProcessInfo.processInfo.systemUptime - $0 } ?? 0)
        case .timer, .pomodoro:
            if let endsAt { return endsAt.timeIntervalSince(now) }
            if let leftWhenPaused { return leftWhenPaused }
            return mode == .timer ? length ?? TimeInterval(minutes * 60) : NotchTimer.length(of: phase)
        }
    }

    func startOrPause() {
        running ? pause() : start()
    }

    func start() {
        let now = Date()
        switch mode {
        case .stopwatch: startedAt = ProcessInfo.processInfo.systemUptime
        case .timer, .pomodoro: endsAt = now.addingTimeInterval(shown(at: now))
        }
        leftWhenPaused = nil
        running = true
        tick()
    }

    func pause() {
        let now = Date()
        switch mode {
        case .stopwatch:
            elapsedBefore = shown(at: now)
            startedAt = nil
        case .timer, .pomodoro:
            leftWhenPaused = max(0, shown(at: now))
            endsAt = nil
        }
        running = false
        ticker?.cancel()
    }

    func split() {
        guard running, mode == .stopwatch else { return }
        splits.append(shown(at: Date()) - splits.reduce(0, +))
    }

    /// Back to the start: the ruler's length, a fresh Pomodoro, the stopwatch at zero.
    func reset() {
        ticker?.cancel()
        (running, endsAt, leftWhenPaused, startedAt, elapsedBefore) = (false, nil, nil, nil, 0)
        length = nil
        pomodorosDone = 0
        splits = []
    }

    /// Changing mode or length while stopped starts that one afresh.
    func choose(_ mode: NotchTimer.Mode) {
        guard mode != self.mode else { return }
        reset()
        self.mode = mode
    }

    private func tick() {
        ticker?.cancel()
        guard mode != .stopwatch else { return }
        var last = Int(shown(at: Date()).rounded(.up))
        ticker = Task { @MainActor [weak self] in
            while let self, self.running, let endsAt = self.endsAt, !Task.isCancelled {
                let left = endsAt.timeIntervalSinceNow, second = Int(left.rounded(.up))
                if left <= 0 { self.finished(); return }
                if second != last, self.mode == .timer, NotchTimer.ticks(at: second) { SoundCues.play(.tick) }
                last = second
                // On the second itself, so the last ten tick evenly.
                try? await Task.sleep(for: .seconds(min(0.25, max(0.005, left - Double(second - 1)))), tolerance: .milliseconds(5))
            }
        }
    }

    private func finished() {
        running = false
        endsAt = nil
        leftWhenPaused = nil
        if mode == .pomodoro {
            let was = phase
            pomodorosDone += 1
            if was == .work {
                onFinish?(phase == .longBreak ? "session done ✓ time for a long break" : "session done ✓ time for a break", .pleasant)
            } else {
                onFinish?("break's over: back to work", .striking)
            }
        } else {
            onFinish?("timer's done ✓", .timer)
        }
    }
}

/// The timer's sounds, macOS's own: a pleasant chime when a work session ends ("Glass", twice,
/// softly apart), a striking alarm when a break ends ("Sosumi", three times close together), and
/// the countdown's end: "Hero" over and over, like a phone's alarm, until stopped.
@MainActor
enum TimerSounds {
    static func ring(_ alarm: NotchTimerClock.Alarm) {
        let (name, times, gap): (String, Int, Double) = switch alarm {
        case .pleasant: ("Glass", 2, 0.9)
        case .striking: ("Sosumi", 3, 0.45)
        case .timer: ("Hero", 1, 0)
        }
        for index in 0..<times {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(index) * gap) {
                NSSound(named: NSSound.Name(name))?.play()
            }
        }
    }

    private static var alarm: Timer?

    /// Rings every 1.2 s until `stopAlarm()`.
    static func startAlarm() {
        stopAlarm()
        ring(.timer)
        alarm = Timer.scheduledTimer(withTimeInterval: 1.2, repeats: true) { _ in
            MainActor.assumeIsolated { ring(.timer) }
        }
    }

    static func stopAlarm() {
        alarm?.invalidate()
        alarm = nil
    }
}
