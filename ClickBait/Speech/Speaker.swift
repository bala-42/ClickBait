import AVFoundation
import ClickBaitCore
import Observation

/// Reads answers aloud with a crew member's voice (`CrewVoice`), on this Mac; the system's until those are downloaded.
/// A Kokoro voice picked before there was a crew (`KokoroVoice`) goes on until somebody is picked. Sentences are queued as they finish streaming in, so speech starts before the whole
/// reply has arrived.
@MainActor
final class Speaker: NSObject {
    /// Called when the first sentence of an answer starts playing.
    var onStart: (() -> Void)?

    /// Who was called by name, for this answer only.
    var guest: CrewMember?

    private let synthesizer = AVSpeechSynthesizer()
    private let settings: AppSettings
    private var pending = 0
    private var hasStarted = false
    /// Kokoro: sentences made one after another (`kokoroChain`) and played in order; `round`
    /// changes on stop, so a stopped answer's leftovers neither play nor count.
    private let audioEngine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    /// The crew's pace: their engine has none of its own.
    private let pace = AVAudioUnitTimePitch()
    private var kokoroChain: Task<Void, Never>?
    private var round = 0

    init(settings: AppSettings) {
        self.settings = settings
        super.init()
        synthesizer.delegate = self
    }

    var isSpeaking: Bool { pending > 0 }

    /// `force`: read even with "Read answers aloud" off (the results card's Listen again).
    func speak(_ sentence: String, force: Bool = false) {
        let text = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !settings.muted, settings.speakAnswers || force, !text.isEmpty else { return }
        if let member = guest ?? CrewVoice.member(in: settings.voiceIdentifier) {
            guard member.says(text) else { return }  // Hush: the long ones are only shown
            if CrewVoice.isInstalled() { return speakWithCrew(text, member: member) }
        }
        if let voice = KokoroVoice.name(in: settings.voiceIdentifier), KokoroVoice.isInstalled {
            speakWithKokoro(text, voice: voice)
            return
        }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = Self.voice(for: settings.voiceIdentifier)
        utterance.rate = Float(settings.speechRate)
        utterance.postUtteranceDelay = 0.05
        pending += 1
        synthesizer.speak(utterance)
    }

    /// Stops immediately and forgets the queue (new question, Escape, dismiss).
    func stop() {
        guest = nil
        // Only when something was queued: asking the synthesizer `isSpeaking` is a call to
        // the speech service that took ~100 ms on the main thread (the companion froze at
        // every press of the talk keys).
        guard pending > 0 || hasStarted else { return }
        pending = 0
        hasStarted = false
        round += 1
        kokoroChain?.cancel()
        kokoroChain = nil
        if player.engine != nil { player.stop() }
        synthesizer.stopSpeaking(at: .immediate)
    }

    private func speakWithKokoro(_ text: String, voice: String) {
        pending += 1
        let round = round
        // The rate slider (0.4…0.62, 0.5 normal) as Kokoro's speed.
        let speed = Float(min(1.3, max(0.75, settings.speechRate / 0.5)))
        let previous = kokoroChain
        kokoroChain = Task { [weak self] in
            await previous?.value
            let samples = await Task.detached(priority: .userInitiated) {
                await KokoroEngine.shared.loadIfInstalled()
                return await KokoroEngine.shared.audio(for: text, voice: voice, speed: speed)
            }.value
            guard let self, !Task.isCancelled, round == self.round else { return }
            guard let samples, let buffer = Self.buffer(samples) else {
                // Kokoro couldn't say it: the system voice does instead.
                let utterance = AVSpeechUtterance(string: text)
                utterance.voice = Self.voice(for: nil)
                utterance.rate = Float(settings.speechRate)
                synthesizer.speak(utterance)
                return
            }
            play(buffer, round: round)
        }
    }

    /// Plays while it's still being made: the first sound comes after a quarter of a second of it, not the whole sentence.
    private func speakWithCrew(_ text: String, member: CrewMember) {
        pending += 1
        let round = round, rate = Float(min(1.25, max(0.8, settings.speechRate / 0.5)))
        let previous = kokoroChain, asked = ContinuousClock.now
        kokoroChain = Task { [weak self] in
            await previous?.value
            var ready: [Float] = [], started = false
            do {
                for try await frame in try await CrewEngine.shared.speech(text, by: member) {
                    guard let self, !Task.isCancelled, round == self.round else { return }
                    ready += frame.samples
                    guard ready.count >= (started ? 1 : 3) * 1_920, let buffer = Self.buffer(ready) else { continue }
                    if !started { Log.app.notice("Crew: \(member.name, privacy: .public) speaking after \(String(describing: ContinuousClock.now - asked), privacy: .public)") }
                    (ready, started) = ([], true)
                    play(buffer, round: round, rate: rate, last: false)
                }
            } catch {
                Log.app.error("Crew: couldn't speak (\(error.localizedDescription, privacy: .public))")
            }
            guard let self, !Task.isCancelled, round == self.round else { return }
            // What's left and a breath, which ends the sentence; nothing at all: the system voice says it.
            if started || !ready.isEmpty, let buffer = Self.buffer(ready + [Float](repeating: 0, count: 2_400)) {
                return play(buffer, round: round, rate: rate)
            }
            let utterance = AVSpeechUtterance(string: text)
            utterance.voice = Self.voice(for: nil)
            utterance.rate = Float(settings.speechRate)
            synthesizer.speak(utterance)
        }
    }

    private func play(_ buffer: AVAudioPCMBuffer, round: Int, rate: Float = 1, last: Bool = true) {
        if player.engine == nil {
            audioEngine.attach(player)
            audioEngine.attach(pace)
            audioEngine.connect(player, to: pace, format: buffer.format)
            audioEngine.connect(pace, to: audioEngine.mainMixerNode, format: buffer.format)
        }
        pace.rate = rate
        pace.bypass = rate == 1
        if !audioEngine.isRunning { try? audioEngine.start() }
        player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            guard last else { return }
            Task { @MainActor in
                guard let self, round == self.round else { return }
                self.utteranceFinished()
            }
        }
        if !player.isPlaying { player.play() }
        utteranceStarted()
    }

    private static func buffer(_ samples: [Float]) -> AVAudioPCMBuffer? {
        guard !samples.isEmpty, let format = AVAudioFormat(standardFormatWithSampleRate: 24_000, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)) else { return nil }
        buffer.frameLength = buffer.frameCapacity
        samples.withUnsafeBufferPointer { source in
            buffer.floatChannelData![0].update(from: source.baseAddress!, count: samples.count)
        }
        return buffer
    }

    /// Plays a sample in Settings.
    func preview() {
        stop()
        guard let member = CrewVoice.member(in: settings.voiceIdentifier) else {
            return speak("Hi, I'm Deckhand. Hold Control and Option, and ask me anything about your screen.", force: true)
        }
        Task { [settings] in
            guard let hello = await CrewTalk.shared.reply(to: "hello", from: member, user: nil, remembers: false, provider: nil),
                  CrewVoice.member(in: settings.voiceIdentifier) == member else { return }
            speak(hello, force: true)
        }
    }

    /// The chosen voice, else the best-quality voice for the system language.
    static func voice(for identifier: String?) -> AVSpeechSynthesisVoice? {
        if let identifier, let voice = AVSpeechSynthesisVoice(identifier: identifier) { return voice }
        let language = AVSpeechSynthesisVoice.currentLanguageCode()
        return AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language == language }
            .max { $0.quality.rawValue < $1.quality.rawValue }
            ?? AVSpeechSynthesisVoice(language: language)
    }

    /// Voices for the Settings picker: the system language's region first, best quality first.
    static var availableVoices: [AVSpeechSynthesisVoice] {
        let language = AVSpeechSynthesisVoice.currentLanguageCode()
        let prefix = String(language.prefix(2))
        return AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix(prefix) }
            .sorted {
                if ($0.language == language) != ($1.language == language) { return $0.language == language }
                if $0.quality != $1.quality { return $0.quality.rawValue > $1.quality.rawValue }
                return $0.name < $1.name
            }
    }

    fileprivate func utteranceStarted() {
        guard !hasStarted, pending > 0 else { return }
        hasStarted = true
        onStart?()
    }

    fileprivate func utteranceFinished() {
        guard pending > 0 else { return }
        pending -= 1
        if pending == 0 { hasStarted = false }
    }
}

extension Speaker: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        Task { @MainActor in self.utteranceStarted() }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.utteranceFinished() }
    }
}

extension AVSpeechSynthesisVoiceQuality {
    var label: String {
        switch self {
        case .premium: "Premium"
        case .enhanced: "Enhanced"
        default: "Default"
        }
    }
}
