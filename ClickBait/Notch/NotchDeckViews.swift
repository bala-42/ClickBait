import ClickBaitCore
import SwiftUI

extension NotchController.Model {
    /// The cards, left to right (`NotchDeck`): the seven, Home in the middle, then jobs past
    /// Manager while they last, the newest next to it (user's ask, 2026-12-28).
    var deck: [Tab] { Tab.cards + jobs.map { .job($0.id) } }

    /// A card is up, with its neighbours beside it (not the morning or the prompter).
    var showsDeck: Bool { tab.isCard && morning == nil && !StudioModel.shared.inNotch }
}

extension NotchController.Model.Tab {
    static let cards: [Self] = [.toolbox, .music, .shelf, .home, .ask, .mirror, .monitor]

    /// In the deck; Settings isn't.
    var isCard: Bool {
        if case .job = self { return true }
        return Self.cards.contains(self)
    }

    /// The card's name, in its header and on its dot.
    @MainActor var cardName: String? {
        switch self {
        case .home: "Home"
        case .job: "Background job"
        case .mirror: "Studio"
        case .shelf: "Inventory"
        case .ask: "Lookup"
        case .monitor: "Manager"
        case .toolbox: "Toolbox"
        case .music: "Playback"
        case .settings: "Settings"
        }
    }

    var symbol: String {
        switch self {
        case .home: "house"
        case .toolbox: "wrench.and.screwdriver"
        case .mirror: "video"
        case .shelf: "archivebox"
        case .ask: "magnifyingglass"
        case .music: "play"
        case .monitor: "waveform.path.ecg.rectangle"
        case .job: "doc.plaintext"
        case .settings: "gearshape"
        }
    }
}

extension BackgroundJobs.Entry {
    /// What a card says about it: how it's going, its answer, or why there isn't one.
    var words: String {
        switch job.status {
        case .working: JobSummary.liveLine(from: liveText, stage: stage)
        case .done(let summary): job.answer.isEmpty ? summary : job.answer
        case .failed(let reason): "Couldn't answer: \(reason)"
        case .stopped: ""
        }
    }

    var goLabel: String { job.kind == .walkthrough || job.kind == .files ? "Show me" : "Go there" }
}
