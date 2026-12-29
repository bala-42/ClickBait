import CoreGraphics
import Foundation

/// ⌘ held by itself over something (user's asks, 2026-12-30): when that's a glance, and not a shortcut or a ⌘-click.
public struct GlanceTrigger: Equatable, Sendable {
    /// How long ⌘ is held, and how long the pointer rests: the Dock at once; Finder later, where ⌘ also picks files one by one.
    public static let hold: TimeInterval = 0.2, dockRest: TimeInterval = 0.08, finderRest: TimeInterval = 0.45, nextRest: TimeInterval = 0.15

    private enum State: Equatable { case idle, held(since: TimeInterval), spent }
    private var state = State.idle

    public init() {}

    public var isHeld: Bool { if case .held = state { true } else { false } }

    /// Another modifier with it makes it something else, until ⌘ is let go.
    public mutating func modifiers(command: Bool, others: Bool, at now: TimeInterval) {
        if !command { state = .idle } else if others { state = .spent } else if state == .idle { state = .held(since: now) }
    }

    /// A key, a click or a scroll with ⌘ down.
    public mutating func used() { if state != .idle { state = .spent } }

    /// `rested`: how long the pointer has been still.
    public func looks(inFinder: Bool, isOpen: Bool, rested: TimeInterval, at now: TimeInterval) -> Bool {
        guard case .held(let since) = state, now - since >= Self.hold else { return false }
        return rested >= (inFinder ? (isOpen ? Self.nextRest : Self.finderRest) : Self.dockRest)
    }
}

/// Where the paper goes, in screen points with y up.
public enum GlanceLayout {
    public enum Side: Sendable { case above, rightOf, leftOf, beside }
    public static let gap: CGFloat = 12, margin: CGFloat = 8

    public struct Place: Equatable, Sendable {
        public let frame: CGRect
        /// It grows to the left: no room on the right.
        public let flipped: Bool
    }

    /// `list` is its width before it grows and `full` at its widest: which way it grows is settled first, so the list never moves from under the pointer.
    public static func place(_ size: CGSize, list: CGFloat, full: CGFloat, at anchor: CGRect, _ side: Side, on screen: CGRect) -> Place {
        let room = screen.insetBy(dx: margin, dy: margin)
        var flipped = false, x: CGFloat, y: CGFloat
        switch side {
        case .above:
            let left = max(min(anchor.midX - list / 2, room.maxX - list), room.minX)
            flipped = left + full > room.maxX
            x = flipped ? left + list - size.width : left
            y = anchor.maxY + gap
        case .rightOf, .leftOf, .beside:
            flipped = side == .leftOf || side == .beside && anchor.maxX + gap + full > room.maxX && anchor.minX - gap - full >= room.minX
            x = flipped ? anchor.minX - gap - size.width : anchor.maxX + gap
            y = side == .beside ? anchor.maxY - size.height : anchor.midY - size.height / 2
        }
        x = max(min(x, room.maxX - size.width), room.minX)
        y = max(min(y, room.maxY - size.height), room.minY)
        return Place(frame: CGRect(x: x, y: y, width: size.width, height: size.height), flipped: flipped)
    }

    /// On the thing, on the paper, or on the way from one to the other.
    public static func keeps(_ pointer: CGPoint, anchor: CGRect, paper: CGRect) -> Bool {
        if paper.insetBy(dx: -16, dy: -16).contains(pointer) || anchor.insetBy(dx: -8, dy: -8).contains(pointer) { return true }
        let across = CGRect(x: max(anchor.minX, paper.minX), y: min(anchor.maxY, paper.maxY), width: min(anchor.maxX, paper.maxX) - max(anchor.minX, paper.minX), height: max(0, paper.minY - anchor.maxY))
        return across.width > 0 && across.contains(pointer)
    }
}
