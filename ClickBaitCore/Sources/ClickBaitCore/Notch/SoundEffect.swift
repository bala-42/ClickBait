import Foundation

/// Deckhand's sounds, by kind (user's asks, 2026-12-27). Cards, notes and pages are recordings (Kenney, public
/// domain; paper made in code only hissed), softened, with a low tap under each and a little room. A bubble is worked out here: a sine that rises and dies away, as real ones do.
public enum SoundEffect: CaseIterable, Sendable {
    public enum Kind: Sendable { case card, note, page, key, bubble, beep }

    /// Cards: fanned out as the notch opens, gathered as it closes, one sliding past, swept off the shelf.
    case fan, gather, slide, sweep
    /// Notes: each of Toolbox's as it comes out, and the lined page drawn out from behind one.
    case deal, takeOut
    /// Pages: into one, and back.
    case turn, turnBack
    /// Bubbles: the ring's come up, the pointer's on one, it's let go there, a message goes, its answer is in.
    case rise, touch, pop, sent, answered
    /// A key pressed on Units' machine: an old typewriter's strike.
    case key
    /// The calculator's: a keyboard's thock, = a deeper one, and its paper clicking up a line.
    case thock, bigThock, feed
    /// Clocks' keys: a small click with a digital watch's pip on it, highest to start and lowest to reset; a flap falling in the last ten seconds; and the wheel passing a minute.
    case startBeep, pauseBeep, resetBeep, tick, detent

    public var kind: Kind {
        switch self {
        case .fan, .gather, .slide, .sweep: .card
        case .deal, .takeOut: .note
        case .turn, .turnBack: .page
        case .key, .thock, .bigThock, .feed: .key
        case .rise, .touch, .pop, .sent, .answered: .bubble
        case .startBeep, .pauseBeep, .resetBeep, .tick, .detent: .beep
        }
    }

    /// Its recordings in the app, played in turn: a run of swipes isn't one sound over and over, and the six notes' step up in pitch. None for a bubble or a beep.
    public var recordings: [String] {
        switch self {
        case .fan: ["card-fan"]
        case .gather: ["card-gather"]
        case .slide: ["card-slide-1", "card-slide-2", "card-slide-3"]
        case .sweep: ["card-sweep"]
        case .deal: (1...6).map { "note-deal-\($0)" }
        case .takeOut: ["note-out-1", "note-out-2"]
        case .turn: ["page-turn"]
        case .turnBack: ["page-back"]
        case .key: (1...4).map { "typewriter-\($0)" }
        case .thock: (1...5).map { "thock-\($0)" }
        case .bigThock: ["thock-big"]
        case .feed: ["paper-feed"]
        case .rise, .touch, .pop, .sent, .answered, .startBeep, .pauseBeep, .resetBeep, .tick, .detent: []
        }
    }

    /// Its loudest moment, 0…1.
    public var level: Double {
        switch self {
        case .touch, .feed, .startBeep, .pauseBeep, .resetBeep: 0.16
        case .deal: 0.16
        case .slide, .tick, .detent: 0.18
        case .gather, .takeOut: 0.22
        case .fan, .sweep: 0.26
        case .turn, .turnBack, .key: 0.3
        case .thock, .bigThock: 0.4
        case .rise: 0.36
        case .pop, .sent, .answered: 0.45
        }
    }

    public static let rate = 44_100

    /// A bubble or a beep, one channel at full loudness, silent at both ends; empty for a recording.
    public var samples: [Float] {
        let raw: [Double] = switch self {
        case .rise: Self.bubbles([(0, 420, 0.5), (0.05, 520, 0.6), (0.10, 640, 0.7), (0.15, 780, 0.8), (0.20, 940, 0.7)], fade: 0.03)
        case .touch: Self.bubbles([(0, 880, 1)], fade: 0.014)
        case .pop: Self.bubbles([(0, 480, 1), (0.045, 960, 0.45)], fade: 0.032)
        case .sent: Self.bubbles([(0, 520, 1)], fade: 0.04)
        case .answered: Self.bubbles([(0, 620, 0.8), (0.09, 830, 1)], fade: 0.04)
        case .startBeep: Self.beep(2093)
        case .pauseBeep: Self.beep(1760)
        case .resetBeep: Self.beep(1397)
        case .tick: Self.noise(0.035, fade: 4) { Self.band($0, 1500) }
        case .detent: Self.noise(0.02, fade: 4) { Self.band($0, 900) }
        case .fan, .gather, .slide, .sweep, .deal, .takeOut, .turn, .turnBack, .key, .thock, .bigThock, .feed: []
        }
        // The ends eased so nothing clicks.
        let top = raw.map(abs).max() ?? 1, ease = Double(Self.rate) * (kind == .beep ? 0.0003 : 0.003)
        return raw.enumerated().map { index, value in
            Float(value / max(top, 1e-9) * min(1, Double(min(index, raw.count - 1 - index)) / ease))
        }
    }

    /// It as a 16-bit WAV.
    public var wav: Data {
        let samples = self.samples
        func bytes<Number: FixedWidthInteger>(_ number: Number) -> Data { withUnsafeBytes(of: number.littleEndian) { Data($0) } }
        let size = UInt32(samples.count * 2), rate = UInt32(Self.rate)
        var data = Data("RIFF".utf8) + bytes(36 + size) + Data("WAVEfmt ".utf8) + bytes(UInt32(16))
        data += bytes(UInt16(1)) + bytes(UInt16(1)) + bytes(rate) + bytes(rate * 2) + bytes(UInt16(2)) + bytes(UInt16(16))
        data += Data("data".utf8) + bytes(size)
        for sample in samples { data += bytes(Int16(max(-1, min(1, sample)) * 32_767)) }
        return data
    }

    /// A digital watch's pip, square but with nothing above what can be played, and a key's click at its start.
    private static func beep(_ pitch: Double) -> [Double] {
        let click = noise(0.007, fade: 3) { band($0, 4000) }
        let top = click.map(abs).max() ?? 1
        return (0..<Int(0.055 * Double(rate))).map { index in
            let time = Double(index) / Double(rate)
            let square = stride(from: 1.0, to: Double(rate) / 2 / pitch, by: 2).reduce(0) { $0 + sin(2 * .pi * pitch * $1 * time) / $1 }
            let loud = min(1, time / 0.004) * min(1, exp((0.025 - time) / 0.007))
            return square * loud * 0.24 + (index < click.count ? click[index] / top * 0.8 : 0)
        }
    }

    /// Noise dying away, the same each time.
    private static func noise(_ length: Double, fade: Double, through filter: ([Double]) -> [Double]) -> [Double] {
        var seed: UInt64 = 42
        let count = Int(length * Double(rate))
        return filter((0..<count).map { index in
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return (Double(seed >> 40) / Double(1 << 23) - 1) * pow(1 - Double(index) / Double(count), fade)
        })
    }

    /// Only what's round `pitch`.
    private static func band(_ sound: [Double], _ pitch: Double) -> [Double] {
        let turn = 2 * .pi * pitch / Double(rate), width = sin(turn) / 2.4
        var (x1, x2, y1, y2) = (0.0, 0.0, 0.0, 0.0)
        return sound.map { x in
            let y = (width * (x - x2) + 2 * cos(turn) * y1 - (1 - width) * y2) / (1 + width)
            (x2, x1, y2, y1) = (x1, x, y1, y)
            return y
        }
    }

    private static func bubbles(_ each: [(at: Double, pitch: Double, loud: Double)], fade: Double) -> [Double] {
        let length = (each.map(\.at).max() ?? 0) + fade * 6
        var out = [Double](repeating: 0, count: Int(length * Double(rate)))
        for bubble in each {
            var phase = 0.0
            for index in Int(bubble.at * Double(rate))..<out.count {
                let time = Double(index) / Double(rate) - bubble.at
                phase += 2 * .pi * bubble.pitch * (1 + 9 * time) / Double(rate)
                out[index] += sin(phase) * bubble.loud * min(1, time / 0.002) * exp(-time / fade)
            }
        }
        return out
    }
}
