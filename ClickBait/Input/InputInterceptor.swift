import AppKit
import ApplicationServices
import Carbon.HIToolbox
import ClickBaitCore

/// Input ClickBait has to *take* rather than just watch (a global monitor can only
/// watch), through an event tap allowed by the Accessibility permission:
/// - Esc, only while ClickBait is busy, so it stops ClickBait without also closing a
///   dialog or leaving full screen in the app in front.
/// - ⇥, the key above it and Esc, only while "finish my sentence" shows its grey words.
/// - ⌥⌘ + right-click: opens a chat to type into, without the app's context menu.
/// - The volume keys, when the notch HUD takes them (`onVolumeKey` says so); otherwise, or
///   if anything fails, they go to macOS as always.
/// Everything else passes through untouched.
@MainActor
final class InputInterceptor {
    /// Whether Esc belongs to ClickBait right now.
    var isBusy: () -> Bool = { false }
    /// Called (on the main thread) for an Esc that was taken.
    var onEscape: () -> Void = {}
    /// Called (on the main thread) for every Esc press, taken or not: lets the notch close
    /// without a global key monitor of its own.
    var onEscapeSeen: () -> Void = {}
    /// ⌥⌘ + right-click: ask by typing.
    var onTypeToAsk: () -> Void = {}
    /// A volume key went down: true if the notch HUD handled it (the key is then taken).
    var onVolumeKey: (_ key: VolumeStep.Key, _ fine: Bool) -> Bool = { _, _ in false }
    /// The brightness keys, when the notch's sky takes them (true: swallowed, as the volume's).
    var onBrightnessKey: (_ key: VolumeStep.Key, _ fine: Bool) -> Bool = { _, _ in false }
    /// ⌘⇥ window switching in macOS's place (user's ask, 2026-12-26, after AltTab): a key while ⌘ is held, or ⌘
    /// let go. True: taken (the app in front never sees it).
    var onSwitcher: (_ key: SwitcherKey) -> Bool = { _ in false }
    enum SwitcherKey { case tab(backwards: Bool), left, right, escape, choose, released }
    fileprivate var swallowSwitcherUp: Int64?
    /// ⌃⌘ + P, arrows while Studio's prompter is up (true: taken, the app in front never sees it).
    var onPrompterKey: (_ keyCode: Int64) -> Bool = { _ in false }
    fileprivate var swallowPrompterUp: Int64?
    /// "Finish my sentence": ⇥, the key above it or Esc while words are offered (true: taken), and every other key as it's typed.
    var onFinish: (_ key: SentenceFinisher.Key) -> Bool = { _ in false }
    var onTyped: (_ characters: String, _ isShortcut: Bool) -> Void = { _, _ in }
    fileprivate var swallowFinishUp: Int64?
    /// The key-up of a taken volume key is taken too.
    fileprivate var swallowVolumeUp: Int?
    /// The matching right-mouse-up is taken too, so the app never sees half a click.
    fileprivate var swallowRightMouseUp = false
    /// The key-up of a taken Esc is taken too (and its repeats), so the app never sees half
    /// a key press.
    fileprivate var swallowEscape = false

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var watchdog: DispatchSourceTimer?

    /// False if the tap couldn't be made (no Accessibility permission yet).
    @discardableResult
    func start() -> Bool {
        guard tap == nil else { return true }
        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
            | CGEventMask(1 << CGEventType.keyUp.rawValue)
            | CGEventMask(1 << CGEventType.rightMouseDown.rawValue)
            | CGEventMask(1 << CGEventType.rightMouseUp.rawValue)
            | CGEventMask(1 << 14)  // NX_SYSDEFINED: the volume keys
            | CGEventMask(1 << CGEventType.flagsChanged.rawValue)  // ⌘ let go: the switcher chooses
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask, callback: escapeTapCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque())
        else {
            Log.input.error("Esc interceptor unavailable (Accessibility not granted?)")
            // Allowed later, it starts then, not at the next launch.
            Task { [weak self] in
                while !AXIsProcessTrusted() { try? await Task.sleep(for: .seconds(3)) }
                try? await Task.sleep(for: .seconds(1))
                self?.start()
            }
            return false
        }
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        self.source = source
        Log.input.notice("Esc interceptor on (listen \(CGPreflightListenEventAccess(), privacy: .public), post \(CGPreflightPostEventAccess(), privacy: .public), accessibility \(AXIsProcessTrusted(), privacy: .public))")
        // macOS can switch a tap off without telling it (a slow answer, or after sleep);
        // without it Esc would reach the app in front while ClickBait is busy. Checked off the
        // main thread: asking the window server waited 258 ms on it once (stall trap,
        // 2026-10-23), freezing the companion.
        let port = TapPort(tap: tap)
        let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
        timer.schedule(deadline: .now() + 3, repeating: 3)
        // @Sendable: not main-actor (a main-actor closure here crashed: Swift checks where it runs).
        timer.setEventHandler { @Sendable in
            guard !CGEvent.tapIsEnabled(tap: port.tap) else { return }
            CGEvent.tapEnable(tap: port.tap, enable: true)
            Log.input.notice("Esc interceptor was off; switched back on")
        }
        timer.resume()
        watchdog = timer
        return true
    }

    /// macOS switches a tap off if it ever answers too slowly; switch it back on.
    fileprivate func reenable() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
        Log.input.notice("Esc interceptor switched off by macOS; back on")
    }
}

/// The tap's port for the background check: CFMachPort calls are thread-safe.
private struct TapPort: @unchecked Sendable {
    let tap: CFMachPort
}

/// What "finish my sentence" needs of a key press, read off the event.
private struct TypedKey: Sendable {
    let code: Int64, flags: CGEventFlags, characters: String, isAboveTab: Bool

    init(_ event: CGEvent) {
        code = event.getIntegerValueField(.keyboardEventKeycode)
        flags = event.flags.intersection([.maskCommand, .maskControl, .maskAlternate, .maskShift])
        // European keyboards have § above ⇥, and ` down by ⇧.
        let keyboard = Int16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeyboardType))
        isAboveTab = code == (KBGetLayoutType(keyboard) == UInt32(kKeyboardISO) ? 10 : 50)
        var length = 0, units = [UniChar](repeating: 0, count: 8)
        event.keyboardGetUnicodeString(maxStringLength: units.count, actualStringLength: &length, unicodeString: &units)
        characters = String(utf16CodeUnits: units, count: min(length, units.count))
    }
}

/// ⇥ and the key above it when words are offered; anything else is typing, passed on.
@MainActor
private func finishKey(_ interceptor: InputInterceptor, _ key: TypedKey, isUp: Bool) -> Bool {
    if isUp {
        defer { if interceptor.swallowFinishUp == key.code { interceptor.swallowFinishUp = nil } }
        return interceptor.swallowFinishUp == key.code
    }
    let takes: SentenceFinisher.Key? = key.code == 48 ? .word : key.isAboveTab ? .all : nil
    if let takes, key.flags.isEmpty, interceptor.onFinish(takes) {
        interceptor.swallowFinishUp = key.code
        return true
    }
    interceptor.onTyped(key.characters, key.flags.contains(.maskCommand) || key.flags.contains(.maskControl))
    return false
}

/// Runs on the main run loop (where the tap's source was added), so main-actor state
/// can be read directly. Must answer quickly: anything slow is dispatched.
private func escapeTapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent,
                               userInfo: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    let interceptor = Unmanaged<InputInterceptor>.fromOpaque(userInfo).takeUnretainedValue()
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        MainActor.assumeIsolated { interceptor.reenable() }
        return Unmanaged.passUnretained(event)
    }
    if type.rawValue == 14 {
        // Media keys: subtype 8; key code in data1's top 16 bits, state 0xA down / 0xB up.
        guard let system = NSEvent(cgEvent: event), system.subtype.rawValue == 8 else { return Unmanaged.passUnretained(event) }
        let code = (system.data1 & 0xFFFF_0000) >> 16, down = (system.data1 & 0xFF00) >> 8 == 0xA
        let volume = VolumeStep.key(forSystemCode: code)
        guard let key = volume ?? BrightnessStep.key(forSystemCode: code) else { return Unmanaged.passUnretained(event) }
        let fine = system.modifierFlags.contains(.option) && system.modifierFlags.contains(.shift)
        let taken = MainActor.assumeIsolated { () -> Bool in
            if !down {
                defer { interceptor.swallowVolumeUp = nil }
                return interceptor.swallowVolumeUp == code
            }
            guard volume != nil ? interceptor.onVolumeKey(key, fine) : interceptor.onBrightnessKey(key, fine) else { return false }
            interceptor.swallowVolumeUp = code
            return true
        }
        return taken ? nil : Unmanaged.passUnretained(event)
    }
    if type == .rightMouseDown || type == .rightMouseUp {
        let flags = event.flags
        let chord = flags.contains(.maskAlternate) && flags.contains(.maskCommand)
            && !flags.contains(.maskControl) && !flags.contains(.maskShift)
        let taken = MainActor.assumeIsolated { () -> Bool in
            if type == .rightMouseUp {
                defer { interceptor.swallowRightMouseUp = false }
                return interceptor.swallowRightMouseUp
            }
            guard chord else { return false }
            interceptor.swallowRightMouseUp = true
            DispatchQueue.main.async { interceptor.onTypeToAsk() }
            return true
        }
        return taken ? nil : Unmanaged.passUnretained(event)
    }
    // ⌘⇥: the window switcher. ⇥ with ⌘ (not ⌥ or ⌃) opens it and moves on; while it's up,
    // ← → Esc ↩ steer it; ⌘ let go chooses. Taken here, before the Dock sees it, so macOS's own
    // is back by itself whenever this tap isn't running (AltTab switches macOS's off instead,
    // and that outlives a crash).
    if type == .flagsChanged {
        if !event.flags.contains(.maskCommand) {
            MainActor.assumeIsolated { _ = interceptor.onSwitcher(.released) }
        }
        return Unmanaged.passUnretained(event)
    }
    if type == .keyDown || type == .keyUp {
        let code = event.getIntegerValueField(.keyboardEventKeycode)
        let flags = event.flags
        let key: InputInterceptor.SwitcherKey? = switch code {
        case 48 where WindowSwitch.opens(command: flags.contains(.maskCommand), option: flags.contains(.maskAlternate), control: flags.contains(.maskControl)):
            .tab(backwards: flags.contains(.maskShift))
        case 123: .left
        case 124: .right
        case 53: .escape
        case 36: .choose
        default: nil
        }
        if let key {
            let taken = MainActor.assumeIsolated { () -> Bool in
                if type == .keyUp {
                    defer { if interceptor.swallowSwitcherUp == code { interceptor.swallowSwitcherUp = nil } }
                    return interceptor.swallowSwitcherUp == code
                }
                guard interceptor.onSwitcher(key) else { return false }
                interceptor.swallowSwitcherUp = code
                return true
            }
            if taken { return nil }
        }
    }
    // Studio's prompter shortcuts: ⌃⌘P pause/carry on, ⌃⌘↑ ↓ cues, ⌃⌘← → slower/faster.
    if type == .keyDown || type == .keyUp {
        let code = event.getIntegerValueField(.keyboardEventKeycode)
        if [35, 123, 124, 125, 126].contains(code) {
            let flags = event.flags
            let chord = flags.contains(.maskControl) && flags.contains(.maskCommand)
                && !flags.contains(.maskAlternate) && !flags.contains(.maskShift)
            let taken = MainActor.assumeIsolated { () -> Bool in
                if type == .keyUp {
                    defer { if interceptor.swallowPrompterUp == code { interceptor.swallowPrompterUp = nil } }
                    return interceptor.swallowPrompterUp == code
                }
                guard chord, interceptor.onPrompterKey(code) else { return false }
                interceptor.swallowPrompterUp = code
                return true
            }
            if taken { return nil }
        }
    }
    if type == .keyDown || type == .keyUp, event.getIntegerValueField(.keyboardEventKeycode) != 53 {
        let key = TypedKey(event), isUp = type == .keyUp
        let taken = MainActor.assumeIsolated { finishKey(interceptor, key, isUp: isUp) }
        if taken { return nil }
    }
    guard type == .keyDown || type == .keyUp, event.getIntegerValueField(.keyboardEventKeycode) == 53 else {
        return Unmanaged.passUnretained(event)
    }
    let repeated = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
    if type == .keyUp || repeated {
        let taken = MainActor.assumeIsolated { () -> Bool in
            let swallow = interceptor.swallowEscape
            if type == .keyUp { interceptor.swallowEscape = false }
            return swallow
        }
        return taken ? nil : Unmanaged.passUnretained(event)
    }
    let taken = MainActor.assumeIsolated { () -> Bool in
        interceptor.swallowEscape = false
        DispatchQueue.main.async { interceptor.onEscapeSeen() }
        guard interceptor.isBusy() else {
            if interceptor.onFinish(.hide) {  // only puts the grey words away
                interceptor.swallowEscape = true
                return true
            }
            Log.input.notice("Esc passed to the front app (ClickBait idle)")
            return false
        }
        Log.input.notice("Esc taken from the front app (ClickBait busy)")
        interceptor.swallowEscape = true
        DispatchQueue.main.async { interceptor.onEscape() }
        return true
    }
    return taken ? nil : Unmanaged.passUnretained(event)
}
