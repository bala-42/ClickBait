import Foundation
import Testing
@testable import ClickBaitCore

struct SoundEffectTests {
    @Test(arguments: SoundEffect.allCases.filter { $0.recordings.isEmpty }) func shortQuietAndWithoutClicks(_ effect: SoundEffect) throws {
        let samples = effect.samples, peak = try #require(samples.map(abs).max())
        #expect(samples.allSatisfy(\.isFinite) && peak > 0.9 && peak <= 1 && effect.level < 0.5)
        #expect(Double(samples.count) / Double(SoundEffect.rate) < 0.5)
        #expect(abs(samples[0]) < 0.01 && abs(samples[samples.count - 1]) < 0.01)
        #expect(effect.samples == samples)  // the same each time
        #expect(effect.wav.count == 44 + samples.count * 2)
    }

    /// Clocks' keys are pips, not thuds, and start, pause and reset step down.
    @Test func theBeepsAreShortAndStepDown() {
        func pitch(_ effect: SoundEffect) -> Int {
            let pip = effect.samples[440..<1540]  // past the click, before it fades
            return zip(pip, pip.dropFirst()).count { $0 < 0 && $1 >= 0 } * SoundEffect.rate / 1100
        }
        let pitches = [SoundEffect.startBeep, .pauseBeep, .resetBeep].map(pitch)
        #expect(zip(pitches, [2093, 1760, 1397]).allSatisfy { abs($0 - $1) < 60 }, "\(pitches)")
        #expect([SoundEffect.startBeep, .pauseBeep, .resetBeep, .tick, .detent].allSatisfy { $0.samples.count < SoundEffect.rate / 15 && $0.level < 0.2 })
    }
}
