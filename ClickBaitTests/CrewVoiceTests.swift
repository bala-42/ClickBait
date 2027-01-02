import ClickBaitCore
import Foundation
import Testing
@testable import ClickBait

@MainActor
struct CrewVoiceTests {
    @Test func everyoneHasAVoiceInTheApp() throws {
        for member in Crew.members {
            let file = try #require(CrewVoice.voiceFile(member), "\(member.name)")
            #expect(try Data(contentsOf: file).count > 20_000, "\(member.name)")
        }
        #expect(CrewVoice.member(in: "crew:kit")?.name == "Kit")
        #expect(CrewVoice.member(in: "kokoro:bf_isabella") == nil && CrewVoice.member(in: nil) == nil && CrewVoice.member(in: "crew:nobody") == nil)
    }

    /// Half a download must not count: loading it would fetch the rest without a click.
    @Test func halfADownloadDoesntCount() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "crew-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data().write(to: folder.appending(path: "ready"))
        #expect(!CrewVoice.isInstalled(in: folder))
        let engine = CrewEngine(folder: folder)
        await #expect(throws: (any Error).self) { _ = try await engine.speech("Hi.", by: Crew.members[0]) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["ready"])
    }

    /// Kept between launches; nobody repeats themselves, and good news is only kept when that's on.
    @Test func whatTheySaidIsKept() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "crew-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let kit = try #require(Crew.member("kit"))
        var said: [String] = []
        for _ in 0..<5 { said.append(try #require(await CrewTalk(file: file).reply(to: "thanks", from: kit, user: nil, remembers: false, provider: nil))) }
        #expect(Set(said).count == 5)
        let talk = CrewTalk(file: file)
        _ = await talk.reply(to: "I passed my exam", from: kit, user: nil, remembers: false, provider: nil)
        #expect(talk.shared.isEmpty)
        _ = await talk.reply(to: "I passed my exam", from: kit, user: nil, remembers: true, provider: nil)
        #expect(CrewTalk(file: file).shared.map(\.words) == ["I passed my exam"])
        talk.forgetAll()
        #expect(CrewTalk(file: file).shared.isEmpty)
        // Called by name, somebody else answers; a real question is nobody's here.
        let magnus = try #require(await talk.reply(to: "Magnus, thanks", from: kit, user: nil, remembers: false, provider: nil))
        #expect(!said.contains(magnus))
        #expect(await talk.reply(to: "Magnus, what's the capital of Peru?", from: kit, user: nil, remembers: false, provider: nil) == nil)
    }
}

/// How soon they start and whether they keep up, with the voices in a folder of your own:
/// `TEST_RUNNER_CLICKBAIT_CREW_BENCH=<folder> … -only-testing:ClickBaitTests/CrewVoiceBench`
@Suite(.enabled(if: ProcessInfo.processInfo.environment["CLICKBAIT_CREW_BENCH"] != nil))
struct CrewVoiceBench {
    @Test func startsSoonAndKeepsUp() async throws {
        let engine = CrewEngine(folder: URL(fileURLWithPath: ProcessInfo.processInfo.environment["CLICKBAIT_CREW_BENCH"] ?? ""))
        func memory() -> Double {
            var info = task_vm_info_data_t(), count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
            _ = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) } }
            return Double(info.phys_footprint) / 1e9
        }
        let before = memory(), loading = ContinuousClock.now
        await engine.warmUp(Crew.members[0])
        print("CREW loaded in \(ContinuousClock.now - loading), memory \(before) → \(memory()) GB")
        for busy in [false, true] {
            let brain = busy ? Task {
                var ask = AskRequest(question: "Explain how a violin makes its sound, in ten sentences.", screenshotJPEG: Data(), screenshotWidth: 0, screenshotHeight: 0, context: ScreenContext())
                ask.detailed = true
                do { for try await _ in OllamaProvider(model: OllamaProvider.defaultModel).stream(ask) {} } catch {}
            } : nil
            if busy { try await Task.sleep(for: .milliseconds(1_500)) }
            for member in [Crew.members[1], Crew.members[4], Crew.members[11]] {
                let start = ContinuousClock.now
                var first: Duration?, samples = 0, latest = 0.0
                for try await frame in try await engine.speech("Your voice is a small file, and it is read by a model on this Mac, which makes the sound as it goes.", by: member) {
                    samples += frame.samples.count
                    let now = ContinuousClock.now - start, seconds = Double(now.components.seconds) + Double(now.components.attoseconds) / 1e18
                    if samples >= 3 * 1_920, first == nil { first = now }
                    // How late a frame came after the sound before it ran out; over 0 is a gap you'd hear.
                    if let first { latest = max(latest, seconds - Double(first.components.attoseconds) / 1e18 - Double(first.components.seconds) - Double(samples - frame.samples.count) / 24_000) }
                }
                print("CREW \(busy ? "brain busy" : "alone") \(member.name): first sound \(first.map { "\($0)" } ?? "none"), \(Double(samples) / 24_000) s in \(ContinuousClock.now - start), gap \(latest)")
                #expect(first != nil)
            }
            brain?.cancel()
        }
    }
}
