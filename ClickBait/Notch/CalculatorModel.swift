import ClickBaitCore
import Foundation
import Observation

/// Toolbox's Calculator (user's ask, 2026-12-30): its keys, its paper as it feeds, and the last sums kept on this Mac.
@MainActor @Observable
final class CalculatorModel {
    static let shared = CalculatorModel(file: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appending(path: "ClickBait/Calculator/paper.json"))

    private(set) var calculator: Calculator
    /// The key that's down.
    private(set) var held: CalcKey?
    /// How far the paper still has to come up to show its new line.
    private(set) var feed: CGFloat = 0
    static let line: CGFloat = 36
    @ObservationIgnored private let file: URL
    @ObservationIgnored private var lift: Task<Void, Never>?
    @ObservationIgnored private var feeding: Task<Void, Never>?

    init(file: URL) {
        self.file = file
        calculator = Calculator(paper: (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([Calculator.Line].self, from: $0) } ?? [])
    }

    /// `tap`: it comes back up by itself (typed, or VoiceOver's).
    func press(_ key: CalcKey, tap: Bool = true) {
        lift?.cancel()
        held = key
        SoundCues.play(key == .equals ? .bigThock : .thock)
        if key != .tear { act { $0.press(key) } }  // the page tears it off, then `tornOff`
        guard tap else { return }
        lift = Task {
            try? await Task.sleep(for: .milliseconds(95))
            if !Task.isCancelled { held = nil }
        }
    }

    func release() { held = nil }

    func reuse(_ line: Calculator.Line) {
        SoundCues.play(.thock)
        act { $0.reuse(line); return false }
    }

    func tornOff() { act { $0.press(.tear) } }

    func copy() {
        Clipboard.copy(calculator.screen.replacingOccurrences(of: "−", with: "-"))
        ToolHooks.say("copied to Clipboard")
    }

    private func act(_ change: (inout Calculator) -> Bool) {
        let before = calculator.paper
        if change(&calculator) { print() }
        if calculator.paper != before { save() }
    }

    /// Up one line in six clicks, as a ratchet turns it.
    private func print() {
        feeding?.cancel()
        feed = Self.line
        SoundCues.play(.feed)
        feeding = Task {
            for step in 1...6 {
                try? await Task.sleep(for: .milliseconds(62))
                if Task.isCancelled { return }
                feed = Self.line * CGFloat(6 - step) / 6
            }
        }
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(calculator.paper).write(to: file, options: .atomic)
        } catch { Log.app.error("Calculator: couldn't save its paper: \(error.localizedDescription, privacy: .public)") }
    }
}
