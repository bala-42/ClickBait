import ClickBaitCore
import SwiftUI

/// A machine's key, seen almost straight on: its foot, its lid `height` above it, and what it says.
struct KeyCap: View, Animatable {
    let frame: CGRect
    var height: Double
    let words: String
    let fill: Color
    var ink = Paper.ink
    var size: CGFloat?
    nonisolated var animatableData: Double {
        get { height }
        set { height = newValue }
    }

    var body: some View {
        let rise = height * 0.62
        let foot = Isometric.ring(x: frame.minX...frame.maxX, y: frame.minY...frame.maxY, corner: 6)
        let lid = Isometric.ring(x: frame.minX + 3.4...frame.maxX - 3.4, y: frame.minY + 1.6...frame.maxY - 3.4, corner: 3)
        let outline = path(Isometric.solid(foot: foot, lid: lid, rise: rise))
        ZStack(alignment: .topLeading) {
            outline.fill(fill)
            outline.stroke(Paper.ink, style: .init(lineWidth: 1.3, lineJoin: .round))
            path(Isometric.top(lid, rise: rise)).stroke(Paper.ink.opacity(0.38), lineWidth: 0.9)
            Text(words).font(.system(size: size ?? (words.count > 4 ? 12 : words.count > 3 ? 14 : 15), weight: .bold)).foregroundStyle(ink).fixedSize()
                .position(x: frame.midX, y: frame.midY - 1 - rise)
        }
    }

    private func path(_ line: Isometric.Line) -> Path {
        Path { path in
            path.addLines(line.points)
            path.closeSubpath()
        }
    }
}
