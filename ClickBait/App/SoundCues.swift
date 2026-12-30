import AVFoundation
import AppKit
import ClickBaitCore

/// Two soft macOS system sounds (C6, 2026-10-20; never HeyClicky's files): one when a
/// background job is done, one when ClickBait needs a yes. Off in the menu (Sounds). Quiet,
/// and never more than one a second.
@MainActor
enum SoundCues {
    enum Cue: String {
        case done = "Glass"
        case needsYou = "Pop"
    }

    private static var lastPlayed = Date.distantPast

    static func play(_ cue: Cue, enabled: Bool) {
        guard enabled, !ScreenSwitches.shared.presenting, Date().timeIntervalSince(lastPlayed) > 1, let sound = NSSound(named: cue.rawValue) else { return }
        lastPlayed = Date()
        sound.volume = 0.35
        sound.play()
    }

    /// Whether Sounds is on. Set at launch, so tests and renders are silent.
    static var on: () -> Bool = { false }
    private static var lastMove = Date.distantPast

    /// Cards, notes and pages as they move, bubbles for the ring and Lookup.
    /// `step`: which of its recordings, else the next one.
    static func play(_ effect: SoundEffect, step: Int? = nil) {
        guard on() else { return }
        if ![.bubble, .beep].contains(effect.kind), ![.deal, .thock, .bigThock, .feed].contains(effect) {  // one move can change the card and its page: one sound
            guard Date().timeIntervalSince(lastMove) > 0.08 else { return }
            lastMove = Date()
        }
        Task { await EffectPlayer.shared.play(effect, step: step) }
    }
}

/// Loads each sound the first time it's needed and plays it, off the main thread so the cards never wait.
private actor EffectPlayer {
    static let shared = EffectPlayer()
    private var players: [String: AVAudioPlayer] = [:]
    private var plays: [SoundEffect: Int] = [:]

    func play(_ effect: SoundEffect, step: Int?) {
        let recordings = effect.recordings, turn = step ?? plays[effect, default: 0]
        plays[effect] = turn + 1
        let name = recordings.isEmpty ? "\(effect)" : recordings[turn % recordings.count]
        guard let player = players[name] ?? Self.load(effect, name) else { return }
        players[name] = player
        player.currentTime = 0
        player.play()
    }

    private static func load(_ effect: SoundEffect, _ name: String) -> AVAudioPlayer? {
        let player = effect.recordings.isEmpty ? try? AVAudioPlayer(data: effect.wav)
            : Bundle.main.url(forResource: name, withExtension: "wav").flatMap { try? AVAudioPlayer(contentsOf: $0) }
        player?.volume = Float(effect.level)
        return player
    }
}
