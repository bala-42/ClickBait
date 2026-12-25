import SwiftUI

/// A shape's lines as a brush pen would leave them (user's ask, 2026-12-25: "it should look
/// hand-drawn"): pressed in at the start, swelling and thinning, lifted off to a point, never
/// quite straight. `amount` draws it on.
struct BrushStroke<Base: Shape>: Shape {
    let base: Base
    var width: CGFloat = 3.4
    var amount: CGFloat = 1

    var animatableData: CGFloat {
        get { amount }
        set { amount = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let strokes = Self.strokes(base.path(in: rect))
        var left = strokes.reduce(0) { $0 + CGFloat($1.count) } * amount
        var ink = Path()
        for (index, points) in strokes.enumerated() where left > 1 {
            Self.brush(Array(points.prefix(Int(left))), of: points.count, seed: Double(index) * 2.4 + Double(points[0].x), width: width, into: &ink)
            left -= CGFloat(points.count)
        }
        return ink
    }

    private static var step: CGFloat { 1.5 }

    /// Every line of the path as points `step` apart.
    private static func strokes(_ path: Path) -> [[CGPoint]] {
        var lines: [[CGPoint]] = [], start = CGPoint.zero
        func curve(_ length: CGFloat, _ at: (CGFloat) -> CGPoint) {
            let count = max(Int(length / 2), 4)
            for part in 1...count { lines[lines.count - 1].append(at(CGFloat(part) / CGFloat(count))) }
        }
        path.forEach { element in
            switch element {
            case .move(let to): lines.append([to]); start = to
            case .line(let to): lines[lines.count - 1].append(to)
            case .quadCurve(let to, let by):
                let from = lines[lines.count - 1].last ?? to
                curve(gap(from, by) + gap(by, to)) { t in mix(mix(from, by, t), mix(by, to, t), t) }
            case .curve(let to, let one, let two):
                let from = lines[lines.count - 1].last ?? to
                curve(gap(from, one) + gap(one, two) + gap(two, to)) { t in
                    let a = mix(from, one, t), b = mix(one, two, t), c = mix(two, to, t)
                    return mix(mix(a, b, t), mix(b, c, t), t)
                }
            case .closeSubpath:
                // A hand goes a little past where it began.
                lines[lines.count - 1].append(start)
                if let next = lines[lines.count - 1].dropFirst().first, gap(start, next) > 0 { lines[lines.count - 1].append(mix(start, next, min(4 / gap(start, next), 1))) }
            }
        }
        return lines.map(evenly).filter { $0.count > 1 }
    }

    private static func evenly(_ points: [CGPoint]) -> [CGPoint] {
        guard var at = points.first else { return [] }
        var even = [at], due = step
        for next in points.dropFirst() {
            while gap(at, next) >= due {
                at = mix(at, next, due / gap(at, next))
                even.append(at)
                due = step
            }
            due -= gap(at, next)
            at = next
        }
        return even
    }

    /// One stroke's outline: out along one side, back along the other, round where it began.
    private static func brush(_ points: [CGPoint], of whole: Int, seed: Double, width: CGFloat, into ink: inout Path) {
        guard points.count > 1 else { return }
        var one: [CGPoint] = [], other: [CGPoint] = []
        let lift = min(CGFloat(whole) * 0.4, 14)  // points over which it leaves the paper
        for index in points.indices {
            let before = points[max(index - 2, 0)], after = points[min(index + 2, points.count - 1)], long = max(gap(before, after), 0.01)
            let across = CGPoint(x: -(after.y - before.y) / long, y: (after.x - before.x) / long)
            let along = Double(index) * Double(step), wander = CGFloat(sin(along / 9 + seed) * 0.55 + sin(along / 21 + seed * 1.7) * 0.6)
            // A slanted tip: thick coming down, thin going across.
            let slant = 0.72 + 0.5 * abs((after.y - before.y) / long * 0.8 + (after.x - before.x) / long * 0.35)
            let grain = 1 + 0.16 * CGFloat(sin(along / 5 + seed * 3))
            let press = min(CGFloat(index) / 3 + 0.6, 1) * min(CGFloat(whole - index) / lift * 0.85 + 0.15, 1)
            let half = width / 2 * slant * grain * press
            let middle = CGPoint(x: points[index].x + across.x * wander, y: points[index].y + across.y * wander)
            one.append(CGPoint(x: middle.x + across.x * half, y: middle.y + across.y * half))
            other.append(CGPoint(x: middle.x - across.x * half, y: middle.y - across.y * half))
        }
        var outline = Path()
        outline.addLines(other + one.reversed())  // the same way round as the dab, or they'd cancel out
        outline.closeSubpath()
        ink.addPath(outline)
        let dab = gap(one[0], other[0]) / 2, first = mix(one[0], other[0], 0.5)
        ink.addEllipse(in: CGRect(x: first.x - dab, y: first.y - dab, width: 2 * dab, height: 2 * dab))
    }

    private static func gap(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
    private static func mix(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint { CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t) }
}
