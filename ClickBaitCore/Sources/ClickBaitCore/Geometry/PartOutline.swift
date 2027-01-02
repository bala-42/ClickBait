import Foundation

/// How far a pointed-at thing's edge is from its point, in each direction, so the
/// triangle's tip stops at the edge instead of on top of it.
public struct PartOutline: Equatable, Sendable {
    public static let directions = 16

    /// Distance from the point to the edge for direction `i`, at `i × 360°/directions`
    /// counter-clockwise from +x, with y pointing up (AppKit's screen convention).
    public var radii: [Double]

    public init(radii: [Double]) {
        self.radii = radii
    }

    /// A box seen from its middle (a button, a menu item).
    public init(width: Double, height: Double) {
        radii = (0..<Self.directions).map { place in
            let angle = Double(place) / Double(Self.directions) * 2 * .pi
            return min(width / 2 / max(abs(cos(angle)), 1e-9), height / 2 / max(abs(sin(angle)), 1e-9))
        }
    }

    /// The edge's distance toward (`dx`, `dy`) (y up), between the two nearest directions.
    public func radius(toward dx: Double, _ dy: Double) -> Double {
        guard radii.count == Self.directions, dx != 0 || dy != 0 else { return 0 }
        var angle = atan2(dy, dx)
        if angle < 0 { angle += 2 * .pi }
        let position = angle / (2 * .pi) * Double(Self.directions)
        let lower = Int(position) % Self.directions
        let upper = (lower + 1) % Self.directions
        let fraction = position - Double(Int(position))
        return radii[lower] * (1 - fraction) + radii[upper] * fraction
    }
}
