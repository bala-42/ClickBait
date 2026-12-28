import ClickBaitCore
import SwiftUI

/// Units' little converting machine (user's ask, 2026-12-28): thin lines on paper, a key for each kind and the answer
/// on its screen. Its solids and the way its keys sink are Hairline's (MIT, see `Isometric`).
struct UnitsMachine: View {
    let kind: UnitKind
    /// On its screen.
    let answer: String
    var pointed: UnitKind?
    let choose: (UnitKind) -> Void
    @State private var hovered: UnitKind?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let size = CGSize(width: 236, height: 196)
    private static let view = Isometric(turn: 27, tilt: 0.56, x: -5...85, y: -27...45, z: -9...26, in: size)
    private static let key = (wide: 20.0, deep: 20.0, rest: 9.0, travel: 6.5)
    private static let coral = Color(hex: 0xF28876)

    var body: some View {
        ZStack(alignment: .topLeading) {
            Block(x: -5...85, y: -27...45, corner: 5, bottom: -9, top: 0, fill: Color(hex: 0xF7D3CB))
            Block(x: -1...81, y: -24 ... -5, corner: 3, bottom: 0, top: 26, fill: Color(hex: 0xFFF3EF))
            screen
            ForEach(Array(UnitKind.allCases.enumerated()), id: \.element) { index, each in
                let column = Double(index % 4), row = Double(index / 4)
                Key(x: column * Self.key.wide, y: row * Self.key.deep, height: height(column, row, each), words: Self.words(each), chosen: each == kind)
                    .animation(reduceMotion ? nil : .interpolatingSpring(mass: 1, stiffness: 190, damping: 18), value: height(column, row, each))
                    .accessibilityElement()
                    .accessibilityLabel(each.rawValue.capitalized)
                    .accessibilityAddTraits(each == kind ? [.isButton, .isSelected] : .isButton)
                    .accessibilityAction { choose(each) }
            }
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            if case .active(let at) = phase { hovered = Self.kind(at: at) } else { hovered = nil }
        }
        .gesture(SpatialTapGesture().onEnded { tap in if let kind = Self.kind(at: tap.location) { choose(kind) } })
        .accessibilityElement(children: .contain)
        .accessibilityLabel("What to convert")
    }

    /// The chosen key stays down, the pointer's sinks and the ones round it follow a little.
    private func height(_ column: Double, _ row: Double, _ each: UnitKind) -> Double {
        var sunk = each == kind ? 0.75 : 0
        if let over = pointed ?? hovered, let index = UnitKind.allCases.firstIndex(of: over) {
            let away = hypot(Double(index % 4) - column, Double(index / 4) - row)
            sunk = max(sunk, away == 0 ? 0.5 : max(0, 0.32 - away * 0.16))
        }
        return Self.key.rest - Self.key.travel * sunk
    }

    static func kind(at point: CGPoint) -> UnitKind? {
        let spot = view.ground(point, z: key.rest), column = Int((spot.x / key.wide).rounded(.down)), row = Int((spot.y / key.deep).rounded(.down))
        return (0..<4).contains(column) && (0..<2).contains(row) ? UnitKind.allCases[row * 4 + column] : nil
    }

    private static func words(_ kind: UnitKind) -> String {
        switch kind {
        case .length: "len"
        case .weight: "kg"
        case .temperature: "°c"
        case .volume: "vol"
        case .speed: "spd"
        case .data: "gb"
        case .time: "hr"
        case .currency: "$ €"
        }
    }

    private var screen: some View {
        let wide = 72 * Self.view.scale, high = 16 * Self.view.scale
        return Text(answer)
            .font(.system(size: 19, weight: .semibold, design: .monospaced))
            .lineLimit(1).minimumScaleFactor(0.4)
            .foregroundStyle(Color(hex: 0xFFE9DC))
            .padding(.horizontal, 9)
            .frame(width: wide, height: high, alignment: .trailing)
            .background(Color(hex: 0x17181B), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .transformEffect(Self.view.upright(4, -5, 21.5))
            .accessibilityHidden(true)
    }

    private static func path(_ line: Isometric.Line) -> Path {
        Path { path in
            path.addLines(line.points)
            if line.closed { path.closeSubpath() }
        }
    }

    /// A solid: its outline filled so it covers what's behind, and its one bevel.
    private struct Block: View {
        let x: ClosedRange<Double>, y: ClosedRange<Double>
        let corner: Double, bottom: Double, top: Double
        let fill: Color

        var body: some View {
            let ring = Isometric.ring(x: x, y: y, corner: corner), outline = path(view.outline(foot: ring, lid: ring, bottom: bottom, top: top))
            let inner = Isometric.ring(x: x.lowerBound + 1.6...x.upperBound - 1.6, y: y.lowerBound + 1.6...y.upperBound - 1.6, corner: corner - 1.2)
            ZStack {
                outline.fill(fill)
                outline.stroke(Paper.ink, style: .init(lineWidth: 1.1, lineJoin: .round))
                path(view.crease(inner, z: top)).stroke(Paper.ink.opacity(0.4), lineWidth: 0.8)
            }
        }
    }

    private struct Key: View, Animatable {
        let x: Double, y: Double
        var height: Double
        let words: String
        let chosen: Bool
        nonisolated var animatableData: Double {
            get { height }
            set { height = newValue }
        }

        var body: some View {
            let foot = Isometric.ring(x: x + 1...x + key.wide - 1, y: y + 1...y + key.deep - 1, corner: 3)
            let lid = Isometric.ring(x: x + 2.4...x + key.wide - 2.4, y: y + 2.4...y + key.deep - 2.4, corner: 2.4)
            let inner = Isometric.ring(x: x + 3.6...x + key.wide - 3.6, y: y + 3.6...y + key.deep - 3.6, corner: 1.4)
            let outline = path(view.outline(foot: foot, lid: lid, bottom: 0.6, top: height))
            ZStack(alignment: .topLeading) {
                outline.fill(chosen ? coral : Color(hex: 0xFFFBF7))
                outline.stroke(Paper.ink, style: .init(lineWidth: 1.1, lineJoin: .round))
                path(view.crease(inner, z: height)).stroke(Paper.ink.opacity(0.4), lineWidth: 0.8)
                Text(words).font(.system(size: 14, weight: .bold)).foregroundStyle(Paper.ink).fixedSize()
                    .frame(width: key.wide * view.scale, height: key.deep * view.scale)
                    .transformEffect(view.flat(x, y, height))
            }
        }
    }
}
