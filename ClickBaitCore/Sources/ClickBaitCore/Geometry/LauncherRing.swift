import Foundation

/// The launcher (user's ask, 2026-12-31, after Launchy; drawn and built afresh): ⌃⇧ and a segmented circle opens out of the
/// companion, Deckhand's own segment at the top, the user's apps, files and folders clockwise after it. Points are from its centre, y up.
public enum LauncherRing {
    /// With Deckhand's, twelve segments.
    public static let most = 11
    /// How long ⌃⇧ is held before it opens by itself: they also begin other apps' shortcuts.
    public static let hold = 0.18
    /// How long the pointer rests on a folder, keys held, before it opens.
    public static let rest = 0.4
    public static let thickness = 66.0

    /// Wider with more in it, so an icon always fits its segment; never too small for the companion and a name in the middle.
    public static func inner(_ count: Int) -> Double { max(64, Double(count) * 52 / (2 * .pi) - thickness / 2) }
    public static func outer(_ count: Int) -> Double { inner(count) + thickness }
    public static let farthest = outer(most + 1)

    /// In the middle, the companion over its name, the two centred as one (user's report, 2026-12-31: the spacing looked "weird"
    /// with the companion alone in the centre). How far each is from it, and the widest name that clears the segments.
    public static let companionUp = 16.0, nameDown = 11.0
    public static func nameWidth(_ count: Int) -> Double { 2 * (pow(inner(count) - 6, 2) - pow(nameDown + 12, 2)).squareRoot() }

    /// The middle of a segment, clockwise from the top.
    public static func degrees(_ index: Int, of count: Int) -> Double { degrees(Double(index), of: count) }
    /// Part of the way between two, for one being moved.
    public static func degrees(_ place: Double, of count: Int) -> Double { place * 360 / Double(max(count, 1)) }

    /// Where round the ring a segment held at `x`, `y` is, however far out; nil too near the centre to tell. Never on the top one,
    /// which stays: past it, it's on the other side.
    public static func held(x: Double, y: Double, of count: Int) -> Double? {
        guard count > 1, hypot(x, y) > 20 else { return nil }
        let angle = (atan2(x, y) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
        return min(max(angle * Double(count) / 360, 1), Double(count - 1))
    }

    /// `item` at segment `index` (the top one is 0), the others closing up behind it.
    public static func moving(_ item: String, to index: Int, in items: [String]) -> [String] {
        guard items.contains(item) else { return items }
        var all = items.filter { $0 != item }
        all.insert(item, at: min(max(index - 1, 0), all.count))
        return all
    }

    public enum Spot: Equatable, Sendable { case middle, segment(Int), outside }
    public static func spot(x: Double, y: Double, of count: Int) -> Spot {
        let reach = hypot(x, y)
        guard count > 0, reach > inner(count) else { return .middle }
        guard reach <= outer(count) + 10 else { return .outside }
        let angle = (atan2(x, y) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
        return .segment(Int((angle * Double(count) / 360).rounded()) % count)
    }

    /// How solid a segment's paper is: Deckhand's the most, then turn about, so no two beside each other are alike.
    public static func paper(_ index: Int) -> Double { index == 0 ? 0.65 : index.isMultiple(of: 2) ? 0.45 : 0.25 }

    /// From `angle`, the short way round to `wanted`: the companion never spins back past the top.
    public static func turn(from angle: Double, to wanted: Double) -> Double {
        var by = (wanted - angle).truncatingRemainder(dividingBy: 360)
        if by > 180 { by -= 360 } else if by < -180 { by += 360 }
        return angle + by
    }

    /// The centre for a pointer at `x`, `y`: there, or as near as keeps all of it on `screen`.
    public static func place(x: Double, y: Double, of count: Int, on screen: Rect) -> Point {
        let room = outer(count) + 14
        return Point(x: min(max(x, screen.minX + room), screen.maxX - room), y: min(max(y, screen.minY + room), screen.maxY - room))
    }

    /// An app's name as people say it (user's ask, 2026-12-31): "Google Chrome" is Chrome, "Visual Studio Code" is VSC. The maker and a
    /// year or version go; what's still three words and long is its initials.
    public static func short(_ name: String) -> String {
        var words = name.split(separator: " ").map(String.init)
        if words.count > 1, ["google", "microsoft", "adobe", "apple", "mozilla", "jetbrains", "autodesk", "affinity"].contains(words[0].lowercased()) { words.removeFirst() }
        while words.count > 1, let last = words.last, last.allSatisfy({ $0.isNumber || $0 == "." }) { words.removeLast() }
        let said = words.joined(separator: " ")
        guard words.count > 2, said.count > 14 else { return said }
        return words.filter { !["for", "of", "the", "and", "&", "-"].contains($0.lowercased()) }.compactMap { $0.first.map(String.init) }.joined().uppercased()
    }

    /// Each once, in order, no more than fit.
    public static func adding(_ new: [String], to items: [String]) -> [String] {
        var all = items
        for path in new where !all.contains(path) && all.count < most { all.append(path) }
        return all
    }
}
