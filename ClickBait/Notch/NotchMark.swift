import ClickBaitCore
import SwiftUI

/// Deckhand's mark: the triangle that sits by the cursor, in the colour of what it's doing
/// (instead of the old face; user's ask, 2026-12-25).
struct Mark: View {
    let mood: MarkMood
    let size: CGFloat
    var badge = false
    /// A colour of its own instead of the mood's (a card's, a dock job's).
    var tint: Color?

    var body: some View {
        let tone = tint ?? Self.color(for: mood)
        EquilateralTriangle()
            .fill(tone)
            .rotationEffect(.degrees(CompanionTriangle.restingAngle))
            .shadow(color: tone.opacity(0.6), radius: size * 0.16)
            .frame(width: size * 0.7, height: size * 0.7)
            .frame(width: size, height: size)
            .overlay(alignment: .topTrailing) { if badge { badgeView(tone: tone) } }
    }

    /// The colour for each mood.
    static func color(for mood: MarkMood) -> Color {
        switch mood {
        case .idle: CompanionTone.idle.color
        case .listening, .thinking: CompanionTone.processing.color
        case .working, .happy: CompanionTone.action.color
        case .error: CompanionTone.problem
        }
    }

    @ViewBuilder private func badgeView(tone: Color) -> some View {
        let mark: String? = switch mood {
        case .thinking: "···"
        case .error: "!"
        case .happy: "✓"
        case .idle, .listening, .working: nil
        }
        if let mark {
            Text(mark)
                .font(.system(size: size * 0.24, weight: .black, design: .rounded))
                .foregroundStyle(.white)
                .padding(.horizontal, size * 0.06)
                .frame(minWidth: size * 0.36, minHeight: size * 0.36)
                .background(tone, in: Capsule())
                .overlay(Capsule().stroke(NotchPalette.well, lineWidth: 1.5))
        }
    }
}

extension OverlayModel {
    /// The mark's mood, from what the companion is doing.
    var markMood: MarkMood {
        if isDictating { return bubble == .listening ? .listening : .thinking }
        if isSnipThinking || isTutorialChecking { return .thinking }
        return switch bubble {
        case .listening: .listening
        case .thinking, .explaining: .thinking
        case .working: .working
        case .done, .greeting, .jobResult: .happy
        case .error: .error
        case .idle, .answer, .hint: .idle
        }
    }
}
