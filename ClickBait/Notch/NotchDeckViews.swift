import ClickBaitCore
import SwiftUI

extension NotchController.Model {
    /// The cards, left to right (`NotchDeck`): jobs (the newest beside TempBox), then the seven,
    /// Home in the middle. Monitor is last, or right after Home while it's live.
    var deck: [Tab] {
        var cards = Tab.cards
        if MonitorModel.shared.live { cards.insert(cards.removeLast(), at: 4) }
        return jobs.reversed().map { .job($0.id) } + cards
    }

    /// A card is up, with its neighbours beside it (not the hello, the morning or the prompter).
    var showsDeck: Bool { tab.isCard && !greeting && morning == nil && !StudioModel.shared.inNotch }
}

extension NotchController.Model.Tab {
    static let cards: [Self] = [.tempBox, .mirror, .shelf, .home, .ask, .music, .monitor]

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
        case .mirror, .shelf, .ask, .monitor, .tempBox: IslandPills.pill(for: self, music: nil)?.name
        case .music: "Playback"
        case .settings, .gallery, .timer, .volume: nil
        }
    }
}

/// The cards either side of the open one, their edges showing: a click brings one in.
struct DeckPeeks: View {
    let model: NotchController.Model
    let onPick: (NotchController.Model.Tab) -> Void

    var body: some View {
        HStack(spacing: 0) {
            peek(-1)
            Spacer(minLength: 0)
            peek(1)
        }
        .padding(.top, 44)
        .padding(.bottom, 14)
    }

    @ViewBuilder private func peek(_ step: Int) -> some View {
        let deck = model.deck
        if let card = NotchDeck.card(from: model.tab, by: step, in: deck) {
            DeckPeek(card: card, job: model.jobs.first { .job($0.id) == card }?.job, leading: step < 0) { onPick(card) }
        }
    }
}

/// One neighbour: a card in its colour running off the notch's edge, with its bean and name.
private struct DeckPeek: View {
    let card: NotchController.Model.Tab
    let job: BackgroundJob?
    let leading: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        let width = CGFloat(NotchPanel.deckPeek) - 4
        let pill = IslandPills.pill(for: card, music: nil)
        let tint = job?.kind.tone.color ?? pill?.tint ?? NotchPalette.secondary
        let shape = UnevenRoundedRectangle(topLeadingRadius: leading ? 0 : 16, bottomLeadingRadius: leading ? 0 : 16,
                                           bottomTrailingRadius: leading ? 16 : 0, topTrailingRadius: leading ? 16 : 0, style: .continuous)
        Button(action: action) {
            VStack(spacing: 6) {
                if let pill {
                    TabBean(pill: pill, size: 26)
                } else if job != nil {
                    Image(systemName: "gearshape.fill").font(.system(size: 18)).foregroundStyle(tint)
                } else {
                    BeanFace(mood: .idle, eyes: .both(.pill()), size: 26, badge: false)
                }
                Text(job == nil ? card.cardName ?? "" : "Job")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(NotchPalette.text)
                    .lineLimit(1)
            }
            .frame(width: width)
            .frame(maxHeight: .infinity)
            .background(shape.fill(tint.opacity(hovering ? 0.5 : 0.28)))
            .overlay(shape.stroke(Color.white.opacity(hovering ? 0.3 : 0.12), lineWidth: 1))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(job?.question ?? card.cardName ?? "")
        .accessibilityLabel("\(leading ? "Previous" : "Next") card: \(job?.question ?? card.cardName ?? "")")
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
