import ClickBaitCore
import SwiftUI

extension NotchController.Model {
    /// The cards, left to right (`NotchDeck`): jobs (the newest beside Studio), then the five.
    var deck: [Tab] { jobs.reversed().map { .job($0.id) } + Tab.cards }
}

extension NotchController.Model.Tab {
    static let cards: [Self] = [.mirror, .shelf, .home, .ask, .music]

    /// In the deck; settings and the bubbles' pages aren't.
    var isCard: Bool {
        if case .job = self { return true }
        return Self.cards.contains(self)
    }

    /// The card's name, in its header and on its dot.
    @MainActor var cardName: String? {
        switch self {
        case .home: "Home"
        case .job: "Background job"
        case .mirror, .shelf, .ask: IslandPills.pill(for: self, music: nil)?.name
        case .music: "Playback"
        case .settings, .gallery, .timer, .volume: nil
        }
    }
}

/// The deck's dots in the open notch's bottom margin: where you are, and a click to go there.
/// Job cards' dots take their job's colour.
struct DeckDots: View {
    let model: NotchController.Model
    let onPick: (NotchController.Model.Tab) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(model.deck, id: \.self) { card in
                let on = card == model.tab
                Button { onPick(card) } label: {
                    Capsule()
                        .fill(color(card).opacity(on ? 1 : 0.45))
                        .frame(width: on ? 14 : 5, height: 5)
                        .padding(.bottom, 2)
                        .frame(width: on ? 26 : 18, height: 14, alignment: .bottom)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(label(card))
                .accessibilityLabel(label(card))
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    private func job(_ card: NotchController.Model.Tab) -> BackgroundJob? {
        guard case .job(let id) = card else { return nil }
        return model.jobs.first { $0.id == id }?.job
    }

    private func color(_ card: NotchController.Model.Tab) -> Color { job(card)?.kind.tone.color ?? NotchPalette.text }

    private func label(_ card: NotchController.Model.Tab) -> String {
        job(card).map { "Background job: \($0.question)" } ?? card.cardName ?? ""
    }
}

/// A background job as a card, there only while the job is in the dock: what was asked, how it's
/// going or its answer, and the same buttons as its dock card.
struct JobNotchCard: View {
    let entry: BackgroundJobs.Entry
    let onGoThere: () -> Void
    /// Stops it while it works; clears it once it's finished.
    let onRemove: () -> Void

    var body: some View {
        let job = entry.job, tone = job.kind.tone
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(job.question).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    Text(badge).font(.system(size: 10, weight: .semibold)).foregroundStyle(failed ? CompanionTone.problem : tone.color)
                }
                ScrollView(.vertical, showsIndicators: false) {
                    Text(words)
                        .font(.system(size: 11))
                        .foregroundStyle(NotchPalette.secondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if job.isWorking { CapsuleProgressBar(progress: entry.progress, tone: tone.color) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 8) {
                if case .done = job.status { button(goLabel, onGoThere) }
                button(job.isWorking ? "Stop" : "Clear", onRemove)
            }
            .frame(width: 88)
        }
        .padding(12)
        .frame(height: 98)
        .notchCard(wash: tone.color.opacity(0.3))
    }

    private var failed: Bool { if case .failed = entry.job.status { true } else { false } }

    private var badge: String {
        switch entry.job.status {
        case .working: "running"
        case .done: "done"
        case .failed: "failed"
        case .stopped: "stopped"
        }
    }

    private var words: String {
        switch entry.job.status {
        case .working: JobSummary.liveLine(from: entry.liveText, stage: entry.stage)
        case .done(let summary): entry.job.answer.isEmpty ? summary : entry.job.answer
        case .failed(let reason): "Couldn't answer: \(reason)"
        case .stopped: ""
        }
    }

    private var goLabel: String {
        entry.job.kind == .walkthrough || entry.job.kind == .files ? "Show me" : "Go there"
    }

    private func button(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .frame(maxWidth: .infinity)
                .frame(height: 24)
                .background(Color.white.opacity(0.1), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
