import Foundation

/// The notch's cards in a row, Home in the middle (user's Deckhand notes): job cards, Studio,
/// Inventory, Home, Lookup, Playback. Toolbox (before Studio) and Monitor (last) join when built.
public enum NotchDeck {
    /// The card `step` places along (−1 left, +1 right); nil past either end or off the deck.
    public static func card<Card: Equatable>(from card: Card, by step: Int, in deck: [Card]) -> Card? {
        guard let index = deck.firstIndex(of: card), deck.indices.contains(index + step) else { return nil }
        return deck[index + step]
    }
}

/// Scrolling sideways over the open notch, by trackpad or mouse wheel: one card a gesture,
/// whatever its length; scrolling right is the next card, as in any window. A gesture is sideways or up-and-down by how it starts, so a
/// slanted swipe never folds the notch too. Pure.
public struct SwipeGesture: Sendable {
    /// Points of travel before it counts.
    public static let threshold = 40.0
    /// A mouse wheel has no gesture phases: still this long, and the next turn is a new gesture.
    public static let wheelRest = 0.25
    /// A plain wheel counts lines, not points: two are a card.
    public static let wheelLine = 20.0
    /// Travel before a gesture is called sideways or not.
    public static let decides = 6.0

    private var x = 0.0
    private var y = 0.0
    private var sideways: Bool?
    private var fired = false

    public init() {}

    public var isSideways: Bool { sideways == true }
    /// Too little travel yet to tell sideways from up and down.
    public var isUndecided: Bool { sideways == nil }

    /// One scroll event (not momentum): +1 is the next card, −1 the one before.
    public mutating func add(deltaX: Double, deltaY: Double, began: Bool = false, ended: Bool = false) -> Int? {
        if began { self = SwipeGesture() }
        defer { if ended { self = SwipeGesture() } }
        x += deltaX
        y += deltaY
        if sideways == nil, max(abs(x), abs(y)) >= Self.decides { sideways = abs(x) > abs(y) }
        guard isSideways, !fired, abs(x) >= Self.threshold else { return nil }
        fired = true
        return x < 0 ? 1 : -1
    }
}
