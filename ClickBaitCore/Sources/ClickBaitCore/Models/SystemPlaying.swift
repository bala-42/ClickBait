import Foundation

/// What macOS itself says is playing (Control Centre's Now Playing), whatever app or site it
/// comes from, with the picture that source gave macOS. Pure: the app runs the reading script.
public struct SystemPlaying: Decodable, Equatable, Sendable {
    public let app: String
    public let title: String
    public let artist: String
    public let duration: Double
    public let elapsed: Double
    /// When `elapsed` was right (seconds since 1970).
    public let at: Double
    public let rate: Double
    public let artwork: Data?

    public var playing: Bool { rate > 0 }

    /// Nil for no answer, or nothing with a title.
    public static func parse(_ output: Data) -> SystemPlaying? {
        guard let found = try? JSONDecoder().decode(SystemPlaying.self, from: output), !found.title.isEmpty, !found.app.isEmpty else { return nil }
        return found
    }

    public func position(at now: Date) -> Double {
        let moved = playing ? max(0, now.timeIntervalSince1970 - at) * rate : 0
        return duration > 0 ? min(elapsed + moved, duration) : elapsed + moved
    }

    /// Whether this is the track called `other`: a picture is only borrowed for the same one.
    public func isSame(as other: String) -> Bool {
        let clean = { (text: String) in text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        return !clean(other).isEmpty && clean(title) == clean(other)
    }
}
