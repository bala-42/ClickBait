import AVFoundation
import Foundation
import Testing
@testable import ClickBait
import ClickBaitCore
@preconcurrency import WhisperKit

/// Whisper models compared on the same spoken sentences (macOS voices, `say`): word error
/// rate and time per sentence. Opt-in, it downloads models:
/// `TEST_RUNNER_CLICKBAIT_SPEECH_BENCH=1 xcodebuild test … -only-testing:ClickBaitTests/SpeechBenchTests`
struct SpeechBenchTests {
    static let sentences: [(voice: String, text: String)] = [
        ("Samantha", "Where is the share button in Safari"),
        ("Daniel", "Remind me to call Mum at six tomorrow evening"),
        ("Karen", "Find that note about the plumber coming on Thursday"),
        ("Rishi", "Open System Settings and turn on Night Shift"),
        ("Samantha", "Explain what this Python error means and how to fix it"),
        ("Daniel", "Set the volume to thirty percent"),
        ("Karen", "How do I clear my browsing history in Google Chrome"),
        ("Rishi", "Show me the picture of the airport from last March"),
        ("Samantha", "Summarise this article in three bullet points"),
        ("Daniel", "What's the difference between Kubernetes and Docker Compose"),
        ("Rishi", "Send the invoice PDF to Priya over AirDrop"),
        ("Karen", "Turn this paragraph into a polite email to my landlord"),
    ]
    static let models = ["openai_whisper-small.en", "openai_whisper-large-v3-v20240930_turbo_632MB"]

    /// The app's own Parakeet on the same sentences, from a SpeechModels folder that has it:
    /// `TEST_RUNNER_CLICKBAIT_PARAKEET=<folder>`. Needs no network.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["CLICKBAIT_PARAKEET"] != nil))
    func parakeet() async throws {
        let path = try #require(ProcessInfo.processInfo.environment["CLICKBAIT_PARAKEET"])
        let base = URL(fileURLWithPath: path, isDirectory: true), clips = try Self.spoken()
        #expect(ParakeetSpeech.isInstalled(in: base))
        let speech = ParakeetSpeech()
        let loadStart = ContinuousClock.now
        try await speech.load(from: base)
        let loaded = ContinuousClock.now - loadStart
        var errors = 0, words = 0
        var total: Duration = .zero
        for (index, clip) in clips.enumerated() {
            let start = ContinuousClock.now
            let heard = try await speech.transcribe(clip).text
            total += ContinuousClock.now - start
            let expected = Self.words(Self.sentences[index].text)
            errors += Self.distance(expected, Self.words(heard))
            words += expected.count
            print("[parakeet] \(heard)")
        }
        #expect(try await speech.transcribe([Float](repeating: 0, count: 2_000)).text.isEmpty)  // too short, silent: no words, no error
        print("BENCH parakeet: WER \(String(format: "%.1f", 100 * Double(errors) / Double(words)))% · \(total / clips.count) per sentence · load \(loaded)")
        #expect(Double(errors) / Double(words) < 0.15)
    }

    /// Parakeet and Whisper Large Turbo together, through the app's own `SpeechModelManager`, from a
    /// SpeechModels folder that has both: `TEST_RUNNER_CLICKBAIT_PAIR=<folder>`. Needs no network.
    @MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["CLICKBAIT_PAIR"] != nil))
    func thePairHearsOtherLanguagesAndNames() async throws {
        let base = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["CLICKBAIT_PAIR"]), isDirectory: true)
        let name = "speech-pair-test", defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = AppSettings(defaults: defaults)
        #expect(settings.speechModel == .pair)
        settings.setSpeechModelFolder(base.appending(path: "models/argmaxinc/whisperkit-coreml/openai_whisper-\(SpeechModel.turbo.rawValue)"), for: .turbo)
        let speech = SpeechModelManager(settings: settings, baseDirectory: base)
        speech.loadIfInstalled()
        for _ in 0..<600 where !speech.isReady { try await Task.sleep(for: .milliseconds(200)) }
        try #require(speech.isReady, "\(speech.state)")
        func hear(_ voice: String, _ text: String, _ prompt: String? = nil) async throws -> String {
            let clip = try Self.clip(voice, text, "pair"), start = ContinuousClock.now
            let heard = try await speech.transcribe(clip, prompt: prompt)
            print("BENCH pair \(ContinuousClock.now - start): \(heard)")
            return heard
        }
        #expect(try await hear("Samantha", "Where is the share button in Safari") == "Where is the share button in Safari?")
        #expect(try await hear("Anna", "Wo finde ich die Einstellungen für den Drucker").contains("Einstellungen für den Drucker"))
        #expect(try await hear("Tingting", "明天早上提醒我给妈妈打电话").contains("妈妈打电话"))
        #expect(try await hear("Vani", "நாளை காலை அம்மாவை அழைக்க நினைவூட்டு").contains("அம்மாவை"))
        // A made-up name on the user's list, or on screen (user's report, 2026-12-31).
        let names = OwnWords("").adding(screen: ["TypeWhisper", "WhatsApp"])
        for voice in ["Samantha", "Daniel", "Karen", "Rishi"] {
            for said in ["Type Whisper", "I just tried Type Whisper and it was hard to dictate"] {
                let clip = try Self.clip(voice, said, "pair"), plain = try await speech.transcribe(clip, prompt: "Atlas.")
                let heard = try await speech.transcribe(clip, prompt: "Atlas.", words: names)
                print("BENCH names \(voice): \(plain) → \(heard)")
                #expect(heard.contains("TypeWhisper"))
            }
        }
        #expect(try await hear("Rishi", "Send the invoice PDF to Priya over AirDrop", "Messages Priya Raghunathan invoice.pdf Share AirDrop").contains("Priya "))
    }

    /// What the pair hands to Whisper (`SpeechModel.pair`).
    @Test func parakeetIsOnlySureOfClearSpeechItKnows() {
        #expect(ParakeetSpeech.isSure(0.84, names: false) && !ParakeetSpeech.isSure(0.79, names: false))
        #expect(!ParakeetSpeech.isSure(0.89, names: true) && ParakeetSpeech.isSure(0.97, names: true))
        #expect(SpeechModel.pair.usesParakeet && SpeechModel.pair.whisperPart == .turbo)
        #expect(SpeechModel.parakeet.whisperPart == nil && SpeechModel.smallEnglish.whisperPart == .smallEnglish && SpeechModel.apple.whisperPart == nil)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["CLICKBAIT_SPEECH_BENCH"] == "1"))
    func compareWhisperModels() async throws {
        let clips = try Self.spoken()
        let base = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Caches/clickbait-speech-bench")
        for model in Self.models {
            let loadStart = ContinuousClock.now
            let whisper = try await WhisperKit(WhisperKitConfig(model: model, downloadBase: base, verbose: false, logLevel: .none,
                                                                prewarm: true, load: true, download: true))
            let loaded = ContinuousClock.now - loadStart
            var errors = 0, words = 0
            var total: Duration = .zero
            for (index, clip) in clips.enumerated() {
                let start = ContinuousClock.now
                let options = DecodingOptions(language: "en", temperature: 0, skipSpecialTokens: true, withoutTimestamps: true)
                let heard = try await whisper.transcribe(audioArray: clip, decodeOptions: options).map(\.text).joined(separator: " ")
                total += ContinuousClock.now - start
                let expected = Self.words(Self.sentences[index].text)
                errors += Self.distance(expected, Self.words(heard))
                words += expected.count
                print("[\(model)] \(heard.trimmingCharacters(in: .whitespaces))")
            }
            print("BENCH \(model): WER \(String(format: "%.1f", 100 * Double(errors) / Double(words)))% · \(total / clips.count) per sentence · load \(loaded)")
        }
    }

    /// The sentences spoken by macOS voices, 16 kHz mono.
    static func spoken() throws -> [[Float]] {
        try sentences.enumerated().map { try clip($1.voice, $1.text, "\($0)") }
    }

    static func clip(_ voice: String, _ text: String, _ name: String) throws -> [Float] {
        let dir = FileManager.default.temporaryDirectory.appending(path: "speech-bench")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appending(path: "\(name).wav")
        let say = Process()
        say.executableURL = URL(fileURLWithPath: "/usr/bin/say")
        say.arguments = ["-v", voice, "-o", file.path, "--data-format=LEF32@16000", text]
        try say.run()
        say.waitUntilExit()
        let audio = try AVAudioFile(forReading: file)
        let buffer = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: AVAudioFrameCount(audio.length))!
        try audio.read(into: buffer)
        return Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
    }

    static func words(_ text: String) -> [String] {
        text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    /// Word-level edit distance.
    static func distance(_ a: [String], _ b: [String]) -> Int {
        var row = Array(0...b.count)
        for i in 1...max(1, a.count) where !a.isEmpty {
            var previous = row[0]
            row[0] = i
            for j in stride(from: 1, through: b.count, by: 1) {
                let current = row[j]
                row[j] = min(row[j] + 1, row[j - 1] + 1, previous + (a[i - 1] == b[j - 1] ? 0 : 1))
                previous = current
            }
        }
        return a.isEmpty ? b.count : row[b.count]
    }
}
