import AppKit
import Carbon.HIToolbox
import ClickBaitCore
import Observation
import SwiftUI

/// Toolbox's Cleaning mode: every key, click, scroll and trackpad swipe taken by an event tap of its own that
/// exists only while it's on, so the keys can be wiped. Only its Done still gets clicks; if Done
/// can't be found, every click gets through. It stays on until Done (user's ask, 2026-12-27:
/// no time limit), or until its page goes.
/// Until 2026-12-27 it said "locked" without Accessibility, when nothing was (user: "not working at all").
@MainActor @Observable
final class CleaningMode {
    static let shared = CleaningMode()
    var on = false
    /// Accessibility is given: without it macOS lets nothing be locked.
    var allowed = AXIsProcessTrusted()
    /// Why it didn't start.
    var problem: String?
    /// The keys wiped so far, by key code: in memory only, never logged.
    var wiped: Set<Int> = []
    var padWiped = false
    /// Where Done is on the screen, from the top left as Core Graphics counts; nil: not showing.
    @ObservationIgnored var done: () -> CGRect? = { nil }
    @ObservationIgnored private var pressing = false
    @ObservationIgnored private var tap: CFMachPort?
    @ObservationIgnored private var source: CFRunLoopSource?

    func start() {
        guard !on else { return }
        allowed = AXIsProcessTrusted()
        guard allowed, done() != nil else { return }
        // macOS hides the keys from everyone while a password box is typed in, so they can't be taken either.
        guard !IsSecureEventInputEnabled() else {
            problem = "An app is asking for a password, so macOS won't let the keys lock. Close that box, then try again."
            return
        }
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                          eventsOfInterest: Self.taken.reduce(0) { $0 | 1 << CGEventMask($1) },
                                          callback: cleaningTapCallback, userInfo: Unmanaged.passUnretained(self).toOpaque()),
              let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else {
            Log.app.error("Cleaning mode: macOS refused the lock")
            problem = "macOS didn't let Deckhand lock the keys. Switch its Accessibility off and on again in System Settings."
            return
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        (self.tap, self.source) = (tap, source)
        (problem, wiped, padWiped, pressing) = (nil, [], false, false)
        on = true
        Log.app.notice("Cleaning mode on, locked \(CGEvent.tapIsEnabled(tap: tap), privacy: .public)")
    }

    func stop() {
        guard on else { return }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        (tap, source, on) = (nil, nil, false)
        Log.app.notice("Cleaning mode off, \(self.wiped.count, privacy: .public) keys wiped")
    }

    /// Everything but the pointer moving. 14: media keys; 18-20 and 29-34: the trackpad's gestures (swipes
    /// between spaces, Mission Control, pinches), which Core Graphics has no names for.
    static let taken: [UInt32] = [1, 2, 3, 4, 6, 7, 10, 11, 12, 14, 18, 19, 20, 22, 25, 26, 27, 29, 30, 31, 32, 33, 34]

    /// Whether this one is taken, and what it wiped.
    func takes(_ type: UInt32, key: Int, at point: CGPoint) -> Bool {
        switch type {
        case 10, 11, 12:
            if !wiped.contains(key) { wiped.insert(key) }
        case 1:
            pressing = done()?.contains(point) ?? true
            if pressing { return false }
        case 2, 6:  // the rest of a press that began on Done
            if pressing {
                if type == 2 { pressing = false }
                return false
            }
        default: break
        }
        if ![10, 11, 12, 14].contains(type), !padWiped { padWiped = true }
        return true
    }

    fileprivate func reenable() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
    }
}

/// On the main run loop, where the tap's source is.
private func cleaningTapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, userInfo: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    let cleaning = Unmanaged<CleaningMode>.fromOpaque(userInfo).takeUnretainedValue()
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        MainActor.assumeIsolated { cleaning.reenable() }
        return Unmanaged.passUnretained(event)
    }
    let kind = type.rawValue, key = Int(event.getIntegerValueField(.keyboardEventKeycode)), point = event.location
    return MainActor.assumeIsolated { cleaning.takes(kind, key: key, at: point) } ? nil : Unmanaged.passUnretained(event)
}

/// Its page: the keyboard drawn, each key turning white as it's wiped, so the lock can be seen working.
struct CleaningPage: View {
    @State var cleaning = CleaningMode.shared

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 18, weight: .bold))
                    words.font(.system(size: 13)).foregroundStyle(Paper.soft).lineLimit(2)
                }
                Spacer(minLength: 0)
                // Always here, only unseen before the lock: made new at Start, its place was lost, and
                // the user was locked out until time ran out (2026-12-27).
                Button { cleaning.stop() } label: { PillLabel(title: "Done") }
                    .buttonStyle(PlayerPressStyle())
                    .background(DoneSpot(cleaning: cleaning))
                    .opacity(cleaning.on ? 1 : 0)
                    .disabled(!cleaning.on)
                    .accessibilityHidden(!cleaning.on)
            }
            KeyboardDrawing(wiped: cleaning.wiped, padWiped: cleaning.padWiped)
                .opacity(cleaning.on ? 1 : 0.35)
                .overlay {
                    // Away from Done, so the pointer isn't left resting on it while the trackpad is wiped.
                    if !cleaning.on {
                        Button { cleaning.allowed ? cleaning.start() : ToolHooks.allow(.accessibility) } label: {
                            PillLabel(title: !cleaning.allowed ? "Allow" : cleaning.wiped.isEmpty ? "Lock the keys" : "Lock again")
                        }
                        .buttonStyle(PlayerPressStyle())
                    }
                }
        }
        .padding(.horizontal, 8)
        .foregroundStyle(Paper.ink)
        .task {
            while !Task.isCancelled {  // allowed in System Settings meanwhile
                if !cleaning.on, cleaning.allowed != AXIsProcessTrusted() { cleaning.allowed.toggle() }
                try? await Task.sleep(for: .seconds(1))
            }
        }
        // Never locked with no Done to be seen.
        .onDisappear { cleaning.stop() }
    }

    private var title: String {
        if cleaning.on { return "Locked. Wipe away" }
        return !cleaning.allowed ? "Deckhand can't lock the keys yet" : cleaning.wiped.isEmpty ? "Clean your keyboard" : "Unlocked"
    }

    @ViewBuilder private var words: some View {
        if cleaning.on {
            Text("Take your time. Click Done when you're finished.")
        } else if !cleaning.allowed {
            Text("macOS needs you to switch on Accessibility for it first.")
        } else {
            Text(cleaning.problem ?? (cleaning.wiped.isEmpty ? "Lock it, and wiping types and clicks nothing." : "\(count). Everything works again."))
        }
    }

    private var count: String { cleaning.wiped.count == 1 ? "1 key wiped" : "\(cleaning.wiped.count) keys wiped" }
}

private struct PillLabel: View {
    let title: String
    var body: some View {
        Text(title).font(.system(size: 16, weight: .bold)).foregroundStyle(NotchPalette.well)
            .padding(.horizontal, 28).padding(.vertical, 11).background(Paper.ink, in: Capsule()).fixedSize()
    }
}

/// Tells cleaning mode where Done is.
private struct DoneSpot: NSViewRepresentable {
    let cleaning: CleaningMode

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        point(at: view)
        return view
    }

    func updateNSView(_ view: NSView, context: Context) { point(at: view) }

    private func point(at view: NSView) {
        cleaning.done = { [weak view] in
            guard let view, let window = view.window, window.isVisible, let primary = NSScreen.screens.first else { return nil }
            let frame = window.convertToScreen(view.convert(view.bounds, to: nil))
            return CGRect(x: frame.minX, y: primary.frame.height - frame.maxY, width: frame.width, height: frame.height)
        }
    }
}

/// A MacBook's keys under the function row, and the trackpad.
/// shortcut: US letters on the caps, read them from the keyboard's own layout if someone asks.
struct KeyboardDrawing: View {
    let wiped: Set<Int>
    let padWiped: Bool

    struct Key { let code: Int, cap: String, wide: Double }

    private static func keys(_ codes: [Int], _ caps: String) -> [Key] {
        zip(codes, caps.split(separator: " ")).map { Key(code: $0, cap: String($1), wide: 1) }
    }

    /// Each row is 14.5 keys wide.
    static let rows: [[Key]] = [
        keys([50, 18, 19, 20, 21, 23, 22, 26, 28, 25, 29, 27, 24], "` 1 2 3 4 5 6 7 8 9 0 - =") + [Key(code: 51, cap: "⌫", wide: 1.5)],
        [Key(code: 48, cap: "⇥", wide: 1.5)] + keys([12, 13, 14, 15, 17, 16, 32, 34, 31, 35, 33, 30, 42], "Q W E R T Y U I O P [ ] \\"),
        [Key(code: 57, cap: "⇪", wide: 1.75)] + keys([0, 1, 2, 3, 5, 4, 38, 40, 37, 41, 39], "A S D F G H J K L ; '") + [Key(code: 36, cap: "↩", wide: 1.75)],
        [Key(code: 56, cap: "⇧", wide: 2.25)] + keys([6, 7, 8, 9, 11, 45, 46, 43, 47, 44], "Z X C V B N M , . /") + [Key(code: 60, cap: "⇧", wide: 2.25)],
        keys([63, 59, 58], "fn ⌃ ⌥") + [Key(code: 55, cap: "⌘", wide: 1.25), Key(code: 49, cap: "", wide: 5), Key(code: 54, cap: "⌘", wide: 1.25)]
            + keys([61, 123, 126, 125, 124], "⌥ ← ↑ ↓ →"),
    ]

    var body: some View {
        GeometryReader { space in
            let gap = 4.0, high = (space.size.height - 5 * gap) / 6.4
            VStack(spacing: gap) {
                ForEach(Self.rows.indices, id: \.self) { index in
                    let row = Self.rows[index], unit = (space.size.width - gap * Double(row.count - 1)) / row.reduce(0) { $0 + $1.wide }
                    HStack(spacing: gap) {
                        ForEach(row, id: \.code) { key in cap(key.cap, clean: wiped.contains(key.code)).frame(width: unit * key.wide, height: high) }
                    }
                }
                cap("trackpad", clean: padWiped).frame(width: space.size.width * 0.4, height: high * 1.4)
            }
        }
        .animation(Look.Motion.press, value: wiped)
        .animation(Look.Motion.press, value: padWiped)
        .accessibilityHidden(true)
    }

    private func cap(_ text: String, clean: Bool) -> some View {
        RoundedRectangle(cornerRadius: 7, style: .continuous).fill(clean ? Color.white.opacity(0.85) : Paper.ink.opacity(0.09))
            .overlay { Text(text).font(.system(size: 13, weight: .semibold)).foregroundStyle(Paper.ink.opacity(clean ? 1 : 0.6)) }
    }
}
