import Foundation

/// Deckhand's sounds, by kind (user's asks, 2026-12-27). Cards, notes and pages are recordings (Kenney, public
/// domain; paper made in code only hissed), softened, with a low tap under each and a little room. A bubble is worked out here: a sine that rises and dies away, as real ones do.
public enum SoundEffect: CaseIterable, Sendable {
    public enum Kind: Sendable { case card, note, page, key, bubble }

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

    public var kind: Kind {
        switch self {
        case .fan, .gather, .slide, .sweep: .card
        case .deal, .takeOut: .note
        case .turn, .turnBack: .page
        case .key, .thock, .bigThock, .feed: .key
        case .rise, .touch, .pop, .sent, .answered: .bubble
        }
    }

    /// Its recordings in the app, played in turn: a run of swipes isn't one sound over and over, and the six notes' step up in pitch. None for a bubble.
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
        case .rise, .touch, .pop, .sent, .answered: []
        }
    }

    /// Its loudest moment, 0…1.
    public var level: Double {
        switch self {
        case .touch, .feed: 0.16
        case .deal: 0.16
        case .slide: 0.18
        case .gather, .takeOut: 0.22
        case .fan, .sweep: 0.26
        case .turn, .turnBack, .key: 0.3
        case .thock, .bigThock: 0.4
        case .rise: 0.36
        case .pop, .sent, .answered: 0.45
        }
    }

    public static let rate = 44_100

    /// A bubble, one channel at full loudness, silent at both ends; empty for a recording.
    public var samples: [Float] {
        let raw: [Double] = switch self {
        case .rise: Self.bubbles([(0, 420, 0.5), (0.05, 520, 0.6), (0.10, 640, 0.7), (0.15, 780, 0.8), (0.20, 940, 0.7)], fade: 0.03)
        case .touch: Self.bubbles([(0, 880, 1)], fade: 0.014)
        case .pop: Self.bubbles([(0, 480, 1), (0.045, 960, 0.45)], fade: 0.032)
        case .sent: Self.bubbles([(0, 520, 1)], fade: 0.04)
        case .answered: Self.bubbles([(0, 620, 0.8), (0.09, 830, 1)], fade: 0.04)
        case .fan, .gather, .slide, .sweep, .deal, .takeOut, .turn, .turnBack, .key, .thock, .bigThock, .feed: []
        }
        // The ends eased so nothing clicks.
        let top = raw.map(abs).max() ?? 1, ease = Double(Self.rate) * 0.003
        return raw.enumerated().map { index, value in
            Float(value / max(top, 1e-9) * min(1, Double(min(index, raw.count - 1 - index)) / ease))
        }
    }

    /// A bubble as a 16-bit WAV.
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
