/// Modifier keys, independent of AppKit so the hotkey logic can be shared and tested.
public struct Modifiers: OptionSet, Hashable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let control = Modifiers(rawValue: 1 << 0)
    public static let option = Modifiers(rawValue: 1 << 1)
    public static let command = Modifiers(rawValue: 1 << 2)
    public static let shift = Modifiers(rawValue: 1 << 3)
    public static let function = Modifiers(rawValue: 1 << 4)
}

/// Turns modifier changes and key presses into ClickBait's two hotkeys:
///
/// - **Ask** — hold ⌃⌥ (Control+Option) alone, talk, let go.
/// - **Explain / snip** — ⌥⌘ (Option+Command) alone. A tap explains the highlighted
///   text; holding it while tracing or dragging snips part of the screen. Which one it
///   was is decided by the app from what happened between press and release.
/// - **Dictate** — hold fn+⌃ (Function+Control) alone, talk, let go: the words are typed
///   into the focused field (`Dictation`).
/// - **Launch** — ⌃⇧ (Control+Shift) alone, held or tapped: the launcher (`LauncherRing`).
///
/// Pressing any other key, or adding another modifier, means the user is reaching for a
/// real shortcut (⌃⌥←, ⌥⌘Esc, ⌥⌘D…): either chord is cancelled.
public struct ChordDetector: Sendable {
    public enum Event: Equatable, Sendable {
        case askPressed
        case askReleased
        case askCancelled
        case explainPressed
        case explainReleased
        case explainCancelled
        case dictatePressed
        case dictateReleased
        case dictateCancelled
        case launchPressed
        case launchReleased
        case launchCancelled
    }

    public static let ask: Modifiers = [.control, .option]
    public static let explain: Modifiers = [.option, .command]
    public static let dictate: Modifiers = [.control, .function]

    public static let launch: Modifiers = [.control, .shift]

    private var launchHeld = false
    private var last: Modifiers = []
    private var askHeld = false
    private var dictateHeld = false
    private var explainArmed = false

    public init() {}

    public mutating func modifiersChanged(to modifiers: Modifiers) -> [Event] {
        var events: [Event] = []
        let before = last
        last = modifiers

        if modifiers == Self.launch {
            // Only pressed, not what's left as another shortcut's keys come up.
            if !launchHeld, before.isSubset(of: Self.launch) {
                launchHeld = true
                events.append(.launchPressed)
            }
        } else if launchHeld {
            launchHeld = false
            events.append(modifiers.isStrictSubset(of: Self.launch) ? .launchReleased : .launchCancelled)
        }

        if modifiers == Self.ask {
            if !askHeld {
                askHeld = true
                events.append(.askPressed)
            }
        } else if askHeld {
            askHeld = false
            events.append(modifiers.isStrictSuperset(of: Self.ask) ? .askCancelled : .askReleased)
        }

        if modifiers == Self.dictate {
            if !dictateHeld {
                dictateHeld = true
                events.append(.dictatePressed)
            }
        } else if dictateHeld {
            dictateHeld = false
            events.append(modifiers.isStrictSuperset(of: Self.dictate) ? .dictateCancelled : .dictateReleased)
        }

        if modifiers == Self.explain {
            if !explainArmed {
                explainArmed = true
                events.append(.explainPressed)
            }
        } else if explainArmed {
            explainArmed = false
            // Letting go of either key fires; adding a modifier doesn't.
            events.append(modifiers.isStrictSubset(of: Self.explain) ? .explainReleased : .explainCancelled)
        }
        return events
    }

    /// Holding a chord (ask, dictate) or armed for a tap (explain).
    public var isHolding: Bool { askHeld || dictateHeld || explainArmed || launchHeld }

    /// A chord whose keys are no longer down (`live`, read from the keyboard itself) lost its
    /// release: a secure text field or a lost event swallowed it. It is cancelled, never
    /// completed, so a missed release can't send a question (adapted from Sentient OS, AGPL-3.0).
    public mutating func reconcile(live modifiers: Modifiers) -> [Event] {
        var events: [Event] = []
        if askHeld, modifiers != Self.ask { askHeld = false; events.append(.askCancelled) }
        if dictateHeld, modifiers != Self.dictate { dictateHeld = false; events.append(.dictateCancelled) }
        if explainArmed, modifiers != Self.explain { explainArmed = false; events.append(.explainCancelled) }
        if launchHeld, modifiers != Self.launch { launchHeld = false; events.append(.launchCancelled) }
        last = modifiers
        return events
    }

    public mutating func keyPressed() -> [Event] {
        var events: [Event] = []
        if launchHeld {
            launchHeld = false
            events.append(.launchCancelled)
        }
        if explainArmed {
            explainArmed = false
            events.append(.explainCancelled)
        }
        if askHeld {
            askHeld = false
            events.append(.askCancelled)
        }
        if dictateHeld {
            dictateHeld = false
            events.append(.dictateCancelled)
        }
        return events
    }
}
