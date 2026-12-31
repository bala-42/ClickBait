import Testing
@testable import ClickBait

@MainActor @Suite(.serialized)
struct ScreenNamesTests {
    /// Dictation never waits for a slow reading: it goes on with the names it has.
    @Test func aSlowReadingIsNotWaitedFor() async {
        ScreenNames.kept = ["TypeWhisper"]
        defer { ScreenNames.kept = [] }
        // Deaf to being cancelled, like text recognition.
        let slow = Task { await withCheckedContinuation { done in
            Task.detached { try? await Task.sleep(for: .seconds(5)); done.resume() }
        }; return ["WhatsApp"] }
        let start = ContinuousClock.now
        #expect(await ScreenNames.within(.milliseconds(100), slow) == ["TypeWhisper"])
        #expect(ContinuousClock.now - start < .seconds(3))
        #expect(await ScreenNames.within(.seconds(1), nil) == ["TypeWhisper"])
    }
}
