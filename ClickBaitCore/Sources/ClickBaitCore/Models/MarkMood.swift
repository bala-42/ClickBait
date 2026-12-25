/// What Deckhand is doing, for its mark's colour and badge.
public enum MarkMood: String, CaseIterable, Sendable {
    /// Following along, nothing happening.
    case idle
    /// The microphone is on (asking or dictating).
    case listening
    /// The model is working out an answer.
    case thinking
    /// A command is running.
    case working
    /// A command finished.
    case happy
    /// Something went wrong.
    case error
}
