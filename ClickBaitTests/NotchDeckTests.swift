import AppKit
import ClickBaitCore
import Testing
@testable import ClickBait

/// The notch's card deck: its order, moving along it, and each card drawn (PNGs in the
/// temporary folder, as `NotchSmokeTests`).
@MainActor
struct NotchDeckTests {
    private func makeNotch() throws -> (NotchController, AppSettings) {
        let settings = AppSettings(defaults: try #require(UserDefaults(suiteName: "NotchDeckTests-\(UUID())")))
        return (NotchController(settings: settings, speech: SpeechModelManager(settings: settings),
                                speaker: Speaker(settings: settings)), settings)
    }

    private func entry(_ question: String, _ kind: BackgroundJob.Kind) -> BackgroundJobs.Entry {
        .init(job: BackgroundJob(question: question, kind: kind, homeBundleID: nil, homePID: nil, conversation: Conversation()), task: nil)
    }

    @Test func homeIsInTheMiddleAndJobsAreLeftOfTempBox() throws {
        let (notch, _) = try makeNotch()
        #expect(notch.model.deck == [.tempBox, .mirror, .shelf, .home, .ask, .music, .monitor])
        let newest = entry("b", .answer), oldest = entry("a", .files)
        notch.jobsChanged([newest, oldest])
        #expect(notch.model.deck == [.job(oldest.id), .job(newest.id), .tempBox, .mirror, .shelf, .home, .ask, .music, .monitor])
    }

    @Test func browsingMovesEndsTheHintAndKeepsTheCameraOff() throws {
        let (notch, settings) = try makeNotch()
        defer { StudioModel.shared.cameraWaits = false }
        #expect(!settings.notchDeckSeen)
        notch.model.browse(.mirror)
        #expect(notch.model.tab == .mirror)
        #expect(notch.model.slide.step == -1)
        #expect(StudioModel.shared.cameraWaits)
        #expect(settings.notchDeckSeen)
        notch.model.browse(.settings)  // not a card
        #expect(notch.model.tab == .mirror)
    }

    @Test func aFinishedJobsCardGoesBackToHome() throws {
        let (notch, _) = try makeNotch()
        let job = entry("Convert these", .files)
        notch.jobsChanged([job])
        notch.model.browse(.job(job.id))
        #expect(notch.model.tab == .job(job.id))
        notch.jobsChanged([])
        #expect(notch.model.tab == .home)
    }

    @Test func everyCardDraws() throws {
        let (notch, settings) = try makeNotch()
        StudioModel.shared.cameraWaits = true
        defer { StudioModel.shared.cameraWaits = false }
        let running = entry("Convert these ten pictures to JPEG", .files)
        var done = entry("What does this error mean?", .answer)
        done.job.complete(answer: "The settings file is missing, so the app has no address to connect to. Create it from the example and start again.",
                          conversation: Conversation())
        notch.jobsChanged([done, running])
        let folder = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-notch")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let cards: [(String, NotchController.Model.Tab)] = [
            ("job-running", .job(running.id)), ("job-done", .job(done.id)), ("studio", .mirror),
            ("inventory", .shelf), ("home-hint", .home), ("lookup", .ask), ("playback", .music), ("monitor", .monitor), ("tempbox", .tempBox),
        ]
        for (name, tab) in cards {
            if name == "lookup" { settings.notchDeckSeen = true }
            let rep = try #require(notch.snapshot(.expanded, tab: tab), "\(name)")
            try rep.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "deck-\(name).png"))
        }
        print("DECK_RENDERS \(folder.path)")
    }
}
