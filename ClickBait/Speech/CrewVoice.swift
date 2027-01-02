import ClickBaitCore
import FluidAudio
import Foundation
import Observation

/// The crew's voices (user's pick of sixteen, 2027-01-02). Each was made from a written description with Qwen3-TTS
/// VoiceDesign (Apache 2.0), Imogen's from Kokoro's stock voice Isabella (Apache 2.0), and is kept as a 0.4 MB file in the app; PocketTTS (Kyutai, CC BY 4.0),
/// which comes with FluidAudio, speaks with them on this Mac. The engine (about 525 MB) downloads only for a click.
enum CrewVoice {
    static let prefix = "crew:"

    static func member(in identifier: String?) -> CrewMember? {
        guard let identifier, identifier.hasPrefix(prefix) else { return nil }
        return Crew.member(String(identifier.dropFirst(prefix.count)))
    }

    static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "ClickBait/Voices", directoryHint: .isDirectory)
    }

    static func voiceFile(_ member: CrewMember) -> URL? { Bundle.main.url(forResource: "crew-\(member.id)", withExtension: "bin") }

    /// Everything the engine looks for when it loads: with one of these missing it would fetch it itself, and nothing
    /// may download without a click.
    private static let parts = ["encoder_recover_pinv.bin"] + ["cond_prefill.mlmodelc/coremldata.bin", "flow_decoder_fused.mlmodelc/coremldata.bin",
        "flowlm_step.mlmodelc/coremldata.bin", "mimi_decoder.mlmodelc/coremldata.bin", "constants_bin/bos_before_voice.bin", "constants_bin/bos_emb.bin",
        "constants_bin/speaker_proj_weight.bin", "constants_bin/text_embed_table.bin", "constants_bin/tokenizer.model"].map { "v2.1/english_2026-10/" + $0 }

    static func isInstalled(in folder: URL = folder) -> Bool {
        let models = folder.appending(path: "Models/pocket-tts")
        return ([folder.appending(path: "ready")] + parts.map { models.appending(path: $0) }).allSatisfy { FileManager.default.fileExists(atPath: $0.path) }
    }
}

/// The Settings download, like `KokoroDownload`'s.
@MainActor
@Observable
final class CrewDownload {
    static let shared = CrewDownload()
    private(set) var fraction: Double?
    private(set) var problem: String?

    func start() {
        guard fraction == nil else { return }
        fraction = 0
        problem = nil
        Task {
            do {
                try FileManager.default.createDirectory(at: CrewVoice.folder, withIntermediateDirectories: true)
                _ = try await PocketTtsResourceDownloader.ensureModels(language: .english, directory: CrewVoice.folder) { progress in
                    let part = progress.fractionCompleted
                    Task { @MainActor in if CrewDownload.shared.fraction != nil { CrewDownload.shared.fraction = part } }
                }
                // Loaded once before it counts as there: a download cut short doesn't.
                try await CrewEngine.shared.finishInstalling()
            } catch {
                problem = "Couldn't download the voices: \(error.localizedDescription)"
            }
            fraction = nil
        }
    }
}

/// Owns the crew's engine: loaded once, then turns sentences into 24 kHz audio, 80 ms at a time.
actor CrewEngine {
    static let shared = CrewEngine()
    private let folder: URL
    private var manager: PocketTtsManager?
    private var voices: [String: PocketTtsVoiceData] = [:]

    init(folder: URL = CrewVoice.folder) { self.folder = folder }

    func finishInstalling() async throws {
        try await load()
        try Data().write(to: folder.appending(path: "ready"))
    }

    private func load() async throws {
        guard manager == nil else { return }
        let start = ContinuousClock.now
        let loaded = PocketTtsManager(language: .english, directory: folder)
        try await loaded.initialize()
        manager = loaded
        Log.app.notice("Crew voices loaded in \(String(describing: ContinuousClock.now - start), privacy: .public)")
    }

    /// Loads, and says one word silently, so the first answer doesn't wait for it.
    func warmUp(_ member: CrewMember) async {
        guard let frames = try? await speech("Hi.", by: member) else { return }
        do { for try await _ in frames {} } catch {}
    }

    /// The sentence as it's made. Throws when the engine isn't there or the voice can't be read.
    func speech(_ text: String, by member: CrewMember) async throws -> AsyncThrowingStream<PocketTtsSynthesizer.AudioFrame, Error> {
        guard CrewVoice.isInstalled(in: folder) else { throw CocoaError(.fileNoSuchFile) }
        try await load()
        guard let manager else { throw CocoaError(.fileNoSuchFile) }
        if voices[member.id] == nil {
            guard let file = CrewVoice.voiceFile(member) else { throw CocoaError(.fileNoSuchFile) }
            voices[member.id] = try manager.loadClonedVoice(from: file)
        }
        guard let voice = voices[member.id] else { throw CocoaError(.fileReadCorruptFile) }
        return try await manager.synthesizeStreaming(text: text, voiceData: voice)
    }
}
