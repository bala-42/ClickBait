/// A part of the screen Toolbox's Windows can put a window in. Both rectangles are shares of the
/// screen (0 to 1, y down).
public struct WindowPlace: Equatable, Sendable {
    public let title: String
    /// Where the window goes.
    public let part: Rect
    /// Where to click for it on the screen's picture.
    public let zone: Rect

    /// That part of `area`: edges are rounded, not sizes, so neighbours meet exactly.
    public func frame(in area: Rect) -> Rect {
        let left = (area.x + part.minX * area.width).rounded(), right = (area.x + part.maxX * area.width).rounded()
        let top = (area.y + part.minY * area.height).rounded(), bottom = (area.y + part.maxY * area.height).rounded()
        return Rect(x: left, y: top, width: right - left, height: bottom - top)
    }
}

/// How thirds share the whole screen: three windows, or two with one twice the other (user's ask, 2026-12-27).
public enum WindowSplit: String, CaseIterable, Sendable {
    case even, smallFirst, bigFirst
}

/// How Windows divides the screen (user's ask, 2026-12-26: thirds, quarters and sixths too).
public enum WindowGrid: String, CaseIterable, Sendable {
    case halves, thirds, quarters, sixths

    /// Whether it can go down the screen as well as across it: halves show both ways at once, quarters are the same either way.
    public var turns: Bool { self == .thirds || self == .sixths }

    /// `rows`: thirds and sixths go down the screen, not across it. `split`: only thirds have one.
    public func places(rows: Bool, split: WindowSplit = .even) -> [WindowPlace] {
        switch self {
        case .halves:
            // Edges are halves, the middle is all of it.
            let third = 1.0 / 3
            return [
                WindowPlace(title: "Left half", part: Rect(x: 0, y: 0, width: 0.5, height: 1), zone: Rect(x: 0, y: 0, width: third, height: 1)),
                WindowPlace(title: "Top half", part: Rect(x: 0, y: 0, width: 1, height: 0.5), zone: Rect(x: third, y: 0, width: third, height: third)),
                WindowPlace(title: "Whole screen", part: Rect(x: 0, y: 0, width: 1, height: 1), zone: Rect(x: third, y: third, width: third, height: third)),
                WindowPlace(title: "Bottom half", part: Rect(x: 0, y: 0.5, width: 1, height: 0.5), zone: Rect(x: third, y: 2 * third, width: third, height: third)),
                WindowPlace(title: "Right half", part: Rect(x: 0.5, y: 0, width: 0.5, height: 1), zone: Rect(x: 2 * third, y: 0, width: third, height: 1)),
            ]
        case .thirds:
            guard split != .even else { return cells(across: rows ? 1 : 3, down: rows ? 3 : 1, "third") }
            let cut = split == .smallFirst ? 1.0 / 3 : 2.0 / 3, names = rows ? ["Top", "Bottom"] : ["Left", "Right"]
            return zip(names, [(0, cut), (cut, 1 - cut)]).map { name, side in
                let part = rows ? Rect(x: 0, y: side.0, width: 1, height: side.1) : Rect(x: side.0, y: 0, width: side.1, height: 1)
                return WindowPlace(title: "\(name) \(side.1 < 0.5 ? "third" : "two-thirds")", part: part, zone: part)
            }
        case .quarters: return cells(across: 2, down: 2, "quarter")
        case .sixths: return cells(across: rows ? 2 : 3, down: rows ? 3 : 2, "sixth")
        }
    }

    private func cells(across: Int, down: Int, _ name: String) -> [WindowPlace] {
        func word(_ index: Int, of count: Int, _ first: String, _ last: String) -> String? {
            count == 1 ? nil : index == 0 ? first : index == count - 1 ? last : "middle"
        }
        return (0..<down).flatMap { row in
            (0..<across).map { column in
                let words = [word(row, of: down, "top", "bottom"), word(column, of: across, "left", "right"), name].compactMap { $0 }.joined(separator: " ")
                let cell = Rect(x: Double(column) / Double(across), y: Double(row) / Double(down), width: 1 / Double(across), height: 1 / Double(down))
                return WindowPlace(title: words.prefix(1).uppercased() + words.dropFirst(), part: cell, zone: cell)
            }
        }
    }
}
