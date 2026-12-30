import CoreGraphics
import Foundation

/// The drawing maths of an isometric line figure, moved to Swift from Hairline (github.com/lucasmarkes/hairline, commit
/// 034f4bf, MIT, © 2026 Lucas Marques; see THIRD_PARTY_NOTICES.md) and changed: x and y on the ground, z up, no perspective.
public struct Isometric: Sendable {
    /// How far the ground is turned, and sin(how high it's seen from).
    let turn: Double, tilt: Double
    public let scale: Double
    var offset = CGPoint.zero
    private var lift: Double { (1 - tilt * tilt).squareRoot() }

    public struct Spot: Sendable { public let x: Double, y: Double; let nx: Double, ny: Double }

    /// Fitted so the box over `x`, `y` and `z` sits in the middle of `size`.
    public init(turn degrees: Double, tilt: Double, x: ClosedRange<Double>, y: ClosedRange<Double>, z: ClosedRange<Double>, in size: CGSize) {
        func corners(_ view: Isometric) -> CGRect {
            var box = CGRect.null
            for px in [x.lowerBound, x.upperBound] { for py in [y.lowerBound, y.upperBound] { for pz in [z.lowerBound, z.upperBound] {
                box = box.union(CGRect(origin: view.point(px, py, pz), size: .zero))
            } } }
            return box
        }
        let plain = corners(Isometric(turn: degrees * .pi / 180, tilt: tilt, scale: 1))
        self.init(turn: degrees * .pi / 180, tilt: tilt, scale: min(size.width / plain.width, size.height / plain.height))
        let box = corners(self)
        offset = CGPoint(x: size.width / 2 - box.midX, y: size.height / 2 - box.midY)
    }

    /// Life-size, with its (0, 0, 0) at `origin`: for one that turns without growing or moving.
    public init(turn degrees: Double, tilt: Double, origin: CGPoint) {
        self.init(turn: degrees * .pi / 180, tilt: tilt, scale: 1)
        offset = origin
    }

    private init(turn: Double, tilt: Double, scale: Double) { (self.turn, self.tilt, self.scale) = (turn, tilt, scale) }

    public func point(_ x: Double, _ y: Double, _ z: Double) -> CGPoint {
        let c = cos(turn), s = sin(turn)
        return CGPoint(x: offset.x + scale * (x * c - y * s), y: offset.y + scale * ((x * s + y * c) * tilt - z * lift))
    }

    /// Where on the level `z` a point of the picture is.
    public func ground(_ at: CGPoint, z: Double) -> CGPoint {
        let c = cos(turn), s = sin(turn), across = (at.x - offset.x) / scale, down = ((at.y - offset.y) / scale + z * lift) / tilt
        return CGPoint(x: across * c + down * s, y: down * c - across * s)
    }

    /// Lays flat writing, sized in the picture's points, on the ground's level `z` from (x, y).
    public func flat(_ x: Double, _ y: Double, _ z: Double) -> CGAffineTransform {
        let at = point(x, y, z), c = cos(turn), s = sin(turn)
        return CGAffineTransform(a: c, b: s * tilt, c: -s, d: c * tilt, tx: at.x, ty: at.y)
    }

    /// Stands it on a wall facing the viewer, its top left at (x, y, z).
    public func upright(_ x: Double, _ y: Double, _ z: Double) -> CGAffineTransform {
        let at = point(x, y, z)
        return CGAffineTransform(a: cos(turn), b: sin(turn) * tilt, c: 0, d: lift, tx: at.x, ty: at.y)
    }

    /// A rounded footprint, each spot with the way it faces.
    public static func ring(x: ClosedRange<Double>, y: ClosedRange<Double>, corner: Double) -> [Spot] {
        let r = max(0, min(corner, (x.upperBound - x.lowerBound) / 2, (y.upperBound - y.lowerBound) / 2)), steps = 5
        let centres = [(x.upperBound - r, y.upperBound - r, 0.0), (x.lowerBound + r, y.upperBound - r, 90), (x.lowerBound + r, y.lowerBound + r, 180), (x.upperBound - r, y.lowerBound + r, 270)]
        return centres.flatMap { cx, cy, from in
            (0...steps).map { step in
                let angle = (from + 90 * Double(step) / Double(steps)) * .pi / 180
                return Spot(x: cx + r * cos(angle), y: cy + r * sin(angle), nx: cos(angle), ny: sin(angle))
            }
        }
    }

    /// A solid's outline, from `foot` at `bottom` to `lid` at `top`.
    public func outline(foot: [Spot], lid: [Spot], bottom: Double, top: Double) -> Line {
        let all = foot.map { point($0.x, $0.y, bottom) } + lid.map { point($0.x, $0.y, top) }
        return Line(points: Self.hull(all), closed: true)
    }

    /// Seen almost straight on instead: a solid whose lid shows `rise` higher up the picture.
    public static func solid(foot: [Spot], lid: [Spot], rise: Double) -> Line {
        Line(points: hull(foot.map { CGPoint(x: $0.x, y: $0.y) } + top(lid, rise: rise).points), closed: true)
    }

    /// That solid's lid.
    public static func top(_ lid: [Spot], rise: Double) -> Line { Line(points: lid.map { CGPoint(x: $0.x, y: $0.y - rise) }, closed: true) }

    /// The one line inside it: the near edge of its lid, which reads as a bevel.
    public func crease(_ ring: [Spot], z: Double) -> Line {
        let near = ring.map { $0.nx * sin(turn) + $0.ny * cos(turn) >= -1e-6 }
        guard let start = ring.indices.first(where: { near[$0] && !near[($0 + ring.count - 1) % ring.count] }) else { return Line(points: [], closed: false) }
        let run = (0..<ring.count).map { (start + $0) % ring.count }.prefix { near[$0] }
        return Line(points: run.map { point(ring[$0].x, ring[$0].y, z) }, closed: false)
    }

    /// Points to draw a line through.
    public struct Line: Sendable {
        public let points: [CGPoint]
        public let closed: Bool
    }

    /// Around the outside of them all.
    public static func hull(_ points: [CGPoint]) -> [CGPoint] {
        let sorted = points.sorted { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
        guard sorted.count > 2 else { return sorted }
        func half(_ points: [CGPoint]) -> [CGPoint] {
            var line: [CGPoint] = []
            for p in points {
                while line.count > 1 {
                    let o = line[line.count - 2], a = line[line.count - 1]
                    guard (a.x - o.x) * (p.y - o.y) - (a.y - o.y) * (p.x - o.x) <= 0 else { break }
                    line.removeLast()
                }
                line.append(p)
            }
            return Array(line.dropLast())
        }
        return half(sorted) + half(sorted.reversed())
    }
}
