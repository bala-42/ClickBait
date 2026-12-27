import Foundation
import Testing
@testable import ClickBaitCore

struct SoundEffectTests {
    @Test(arguments: SoundEffect.allCases.filter { $0.kind == .bubble }) func shortQuietAndWithoutClicks(_ effect: SoundEffect) throws {
        let samples = effect.samples, peak = try #require(samples.map(abs).max())
        #expect(samples.allSatisfy(\.isFinite) && peak > 0.9 && peak <= 1 && effect.level < 0.5)
        #expect(Double(samples.count) / Double(SoundEffect.rate) < 0.5)
        #expect(abs(samples[0]) < 0.01 && abs(samples[samples.count - 1]) < 0.01)
        #expect(effect.samples == samples)  // the same each time
        #expect(effect.wav.count == 44 + samples.count * 2)
    }
}
