import ClickBaitCore
import FluidAudio
import Foundation

/// Parakeet, the fast speech model Handy uses (user's ask, 2026-12-26: https://github.com/cjpais/Handy).
/// Handy is a whole app in Rust, so its model runs here through FluidAudio (Swift, Apache 2.0), on the
/// Neural Engine. This is Parakeet Ultra: Parakeet V3 trained further, the same size and speed, more accurate.
actor ParakeetSpeech {
    private static let version = AsrModelVersion.ultra
    /// What it takes on disk, for the download's progress.
    static let bytes: Int64 = 632_000_000

    /// The library's own name for it, where it downloads to.
    static func folder(in base: URL) -> URL { base.appending(path: "parakeet-ultra", directoryHint: .isDirectory) }

    static func isInstalled(in base: URL) -> Bool { AsrModels.modelsExist(at: folder(in: base), version: version) }

    /// From Hugging Face: only for a click on Download.
    static func download(into base: URL) async throws {
        try await AsrModels.download(to: folder(in: base), version: version)
    }

    /// Sure enough not to ask Whisper. Measured 2026-12-26 on 82 clips: languages it doesn't know scored
    /// 0.79 at most, clear speech it does know 0.84 and up. `names`: dictation has the screen's words for
    /// Whisper to spell names with, and a sentence with an odd name in it scored 0.84–0.92.
    static func isSure(_ confidence: Float, names: Bool) -> Bool { confidence >= (names ? 0.92 : 0.82) }

    private var manager: AsrManager?

    /// Loads the files in exactly that folder: never touches the network.
    func load(from base: URL) async throws {
        guard manager == nil else { return }
        let loaded = AsrManager()
        try await loaded.loadModels(AsrModels.loadLocal(from: Self.folder(in: base), version: Self.version))
        manager = loaded
    }

    func unload() { manager = nil }

    /// Transcribes 16 kHz mono samples, the same input Whisper takes; the language is detected.
    /// `confidence`: how sure it is of its words, 0…1.
    func transcribe(_ samples: [Float]) async throws -> (text: String, confidence: Float) {
        guard let manager else { throw TranscriberError.notLoaded }
        guard !samples.isEmpty else { return ("", 0) }
        // It refuses clips shorter than a moment: a quick "yes" gets silence after it.
        let clip = samples + [Float](repeating: 0, count: max(0, 16_000 - samples.count))
        var state = TdtDecoderState.make(decoderLayers: await manager.decoderLayerCount)
        let heard = try await manager.transcribe(clip, decoderState: &state)
        return (TranscriptCleaner.clean(heard.text), heard.confidence)
    }
}
