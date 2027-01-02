import AppKit
import SwiftUI

/// A panel that can take typing without activating ClickBait — like Spotlight — so
/// the app the user is asking about stays frontmost (and in the screenshots).
private final class ChatPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// The notch shows this conversation: the window keeps its state but never comes on
    /// screen (one switch here instead of one in every show, tuck and untuck path).
    var suppressed = false { didSet { if suppressed { super.order(.out, relativeTo: 0) } } }
    override func orderFront(_ sender: Any?) { if !suppressed { super.orderFront(sender) } }
    override func orderFrontRegardless() { if !suppressed { super.orderFrontRegardless() } }
    override func makeKeyAndOrderFront(_ sender: Any?) { if !suppressed { super.makeKeyAndOrderFront(sender) } }
    override func order(_ place: NSWindow.OrderingMode, relativeTo otherWin: Int) {
        if !suppressed || place == .out { super.order(place, relativeTo: otherWin) }
    }

    /// ClickBait is a menu bar app with no Edit menu, which is what normally turns
    /// ⌘C/⌘V/… into actions — so the panel does it, sending them to the focused text
    /// field or selected answer text through the responder chain.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let action: Selector? = switch (modifiers, event.charactersIgnoringModifiers?.lowercased()) {
        case (.command, "c"): #selector(NSText.copy(_:))
        case (.command, "v"): #selector(NSText.paste(_:))
        case (.command, "x"): #selector(NSText.cut(_:))
        case (.command, "a"): #selector(NSResponder.selectAll(_:))
        case (.command, "z"): Selector(("undo:"))
        case ([.command, .shift], "z"): Selector(("redo:"))
        default: nil
        }
        if let action, NSApp.sendAction(action, to: nil, from: self) { return true }
        return super.performKeyEquivalent(with: event)
    }
}

/// Owns the chat bubble window: pinned where the answer appeared, draggable, sized
/// exactly to its card, open until ✕ or Escape.
@MainActor
final class ChatController {
    let model = ChatModel()
    private var panel: NSPanel?
    #if DEBUG
    /// For the "go there!" check: where the chat is, and whether it's on this desktop.
    var debugPlacement: (frame: CGRect, onThisDesktop: Bool)? { panel.map { ($0.frame, $0.isOnActiveSpace) } }
    #endif

    var isOpen: Bool { panel != nil }
    /// On screen, where the user can read it.
    var isShowing: Bool { isOpen && !model.isTucked && !isAway && !hostedInNotch }
    /// On screen with the keyboard.
    var isInUse: Bool { isShowing && panel?.isKeyWindow == true }
    /// The conversation is shown in the notch's Ask tab instead of this window.
    var hostedInNotch = false { didSet { (panel as? ChatPanel)?.suppressed = hostedInNotch } }
    /// The centre of the companion's triangle now (AppKit): the card shrinks back into it
    /// on closing.
    var companionPoint: (() -> CGPoint)?
    /// The companion at the pointer, as it turns into the chat and back (`OverlayController`).
    struct Companion {
        /// It goes; its colour, or nil when it can't just now.
        var leave: () -> CompanionTone?
        /// A new one pops out at the pointer.
        var spawn: () -> Void
        /// It's back at this point, and flies to the pointer.
        var land: (CGPoint) -> Void
    }
    var companion: Companion?
    private var morphing: Task<Void, Never>?
    /// The companion is the chat's just now: whatever happens, it's given back.
    private var hasCompanion = false
    /// The card is measuring itself, out of sight; the companion is still at the pointer.
    private var isPreparing = false
    /// Where the logo opened: the card grows and shrinks around it.
    private var origin: CGPoint?

    /// Opens with the header logo centred on `logoCenter` (global AppKit points): the
    /// centre of the companion's triangle, so the two line up exactly.
    /// `tucked`: set up in place but not shown yet; `untuck()` grows it out of the companion
    /// when the answer starts arriving.
    func open(logoAt logoCenter: CGPoint, tucked: Bool = false) {
        closeNow()
        model.chat = nil
        setHome()
        homePoint = logoCenter
        trace("open\(tucked ? " (tucked)" : "") at \(Int(logoCenter.x)),\(Int(logoCenter.y))")
        model.messages = []
        model.draft = ""
        model.skill = nil
        model.doing = nil
        model.isBusy = false
        model.isClosing = false

        let panel = ChatPanel(
            contentRect: CGRect(x: 0, y: 0, width: ChatView.width, height: 120),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        // Stays on the desktop it was summoned on: it belongs to that app and window.
        panel.collectionBehavior = [.fullScreenAuxiliary, .ignoresCycle]
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        // Only take the keyboard when the text field is clicked, never on its own.
        panel.becomesKeyOnlyIfNeeded = true
        panel.suppressed = hostedInNotch
        panel.contentView = NSHostingView(rootView: ChatView(model: model))

        model.onCardSizeChange = { [weak self] in self?.fitToCard() }
        self.panel = panel
        origin = logoCenter
        alignLogo(to: logoCenter)
        aim(at: logoCenter, in: panel.frame)
        model.isTucked = tucked
        if !tucked { grow(panel) }
    }

    /// Hides the current chat without treating it as a user close. Its messages are
    /// handed to a background capsule and restored if the user returns to that job.
    func stash() -> [ChatModel.Message] {
        let messages = model.messages
        closeNow()
        model.isClosing = false
        // Its answer goes on in the dock: this chat isn't waiting any more. Left busy, the next
        // chat opened (the same model) ignored what was typed into it (test drive, 2026-10-24).
        model.isBusy = false
        return messages
    }

    /// Restores a stashed conversation at the companion, belonging to its original app.
    func restore(_ messages: [ChatModel.Message], as chat: UUID?, logoAt logoCenter: CGPoint, homeApp: NSRunningApplication?) {
        open(logoAt: logoCenter)
        model.chat = chat
        model.messages = messages
        model.isBusy = false
        if let homeApp {
            homePID = homeApp.processIdentifier
            homeName = homeApp.localizedName
        }
    }

    /// Opens an empty chat (logo on `logoCenter`) with the cursor in the text field,
    /// ready to type. Takes the keyboard without activating ClickBait, like Spotlight.
    func openForTyping(logoAt logoCenter: CGPoint) {
        open(logoAt: logoCenter)
        model.chat = UUID()
        panel?.makeKeyAndOrderFront(nil)
        model.focusRequest += 1
    }

    var isTucked: Bool { model.isTucked }

    // MARK: Belonging to an app

    /// The app the chat was summoned in. While another app is in front it steps away, and
    /// it's back (where it was) when that app is.
    private var homePID: pid_t?
    private var homeName: String?
    /// Hidden because another app is in front.
    private(set) var isAway = false
    /// An answer came in while away: say so where the user is now.
    var onReadyWhileAway: ((String) -> Void)?
    /// The user is back in the chat's app (it's showing again).
    var onBackHome: (() -> Void)?

    /// Where the chat sits: where the companion was when the hotkey was last pressed. It
    /// appears there and stays there, also when it comes back after tucking away.
    private var homePoint: CGPoint?

    /// A hotkey was pressed with the companion at `point`.
    func invoked(at point: CGPoint) {
        homePoint = point
        // Asked from another app while it's away there: it moves here (a walkthrough's
        // checklist went into a chat hidden in Safari).
        if isAway {
            setHome()
            isAway = false
            trace("re-homed to \(homeName ?? "?") by the hotkey")
        }
        trace("hotkey at \(Int(point.x)),\(Int(point.y))")
    }

    /// The app the chat belongs to.
    var homeApp: NSRunningApplication? {
        homePID.flatMap { NSRunningApplication(processIdentifier: $0) }
    }
    var homeBundleID: String? { homeApp?.bundleIdentifier }
    var homeProcessID: Int32? { homePID }

    private func trace(_ message: String) {
        Log.app.notice("Chat: \(message, privacy: .public)")
    }

    private func setHome() {
        let front = NSWorkspace.shared.frontmostApplication
        guard front?.processIdentifier != getpid() else { return }
        homePID = front?.processIdentifier
        homeName = front?.localizedName
    }

    /// A walkthrough moved on to `app`: the chat (its checklist) goes with it.
    func adopt(_ app: NSRunningApplication) {
        guard let panel, app.processIdentifier != getpid() else { return }
        homePID = app.processIdentifier
        homeName = app.localizedName
        if isAway {
            isAway = false
            if !model.isTucked { fadeIn(panel) }
        }
    }

    /// Tucked on purpose (the reply was said by a pill or the pointer): it stays away, its
    /// conversation kept, until a long answer brings it back or a new chat replaces it.
    private(set) var isParked = false

    /// Steps aside for a reply the pills can say, keeping the conversation.
    func park() {
        tuck()
        isParked = model.isTucked
    }
    /// The text field had the keyboard when the chat tucked away: give it back.
    private var refocusOnReturn = false

    /// Shrinks into the companion while the answer is on its way, keeping its place. Pills
    /// and the companion carry on as usual; only this panel steps aside.
    func tuck() {
        guard let panel, !model.isTucked else { return }
        trace("tuck")
        refocusOnReturn = panel.isKeyWindow
        aim(at: companionPoint?() ?? NSEvent.mouseLocation, in: panel.frame)
        model.isTucked = true
        fold(panel) { [weak self] in
            self?.panel?.orderOut(nil)
            self?.panel?.alphaValue = 1
        }
    }

    /// Grows back out of the companion, its logo on the companion's triangle wherever that
    /// is now (like opening), not where the chat was before it tucked away.
    func untuck() {
        guard let panel, model.isTucked else { return }
        isParked = false
        trace("untuck\(isAway ? " while away" : "") to \(homePoint.map { "\(Int($0.x)),\(Int($0.y))" } ?? "the companion")")
        if isAway {
            // Its app isn't in front: it'll be there when the user goes back.
            model.isTucked = false
            if model.messages.last?.role == .assistant { onReadyWhileAway?(homeName ?? "the other app") }
            return
        }
        // Pops out of the companion wherever it is now (the user may have moved since the
        // hotkey), then stays there.
        let logoCenter = companionPoint?() ?? homePoint ?? NSEvent.mouseLocation
        homePoint = logoCenter
        origin = logoCenter
        alignLogo(to: logoCenter)
        aim(at: logoCenter, in: panel.frame)
        grow(panel)
        model.isTucked = false
        if refocusOnReturn {
            refocusOnReturn = false
            panel.makeKey()
            model.focusRequest += 1
        }
    }

    /// Coming back to its app: macOS reports the app active before the slide to its desktop
    /// finishes, and a window shown then lands on the desktop being left (the chat turned
    /// up over Chrome after "let's see!" went back to Claude). Wait for the switch, then
    /// show it on the desktop the user is now on.
    ///
    /// A full-screen app's slide can take longer than that wait (the chat landed on Chrome's
    /// desktop and Claude's had nothing), so for a while afterwards each finished desktop
    /// switch, and a couple of later checks, bring it over if it isn't on the one in view.
    private func showWhenSettled(_ shown: NSPanel) {
        settleTask?.cancel()
        if let spaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver) }
        spaceObserver = nil
        settleTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard let self, isStillHome(shown) else { return }
            bringToCurrentDesktop(shown, fading: true)
            trace("shown at home, on the current desktop (on it: \(shown.isOnActiveSpace))")
            spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.recheckDesktop(shown, reason: "desktop switch finished") }
            }
            for delay in [450, 700, 1_500] {  // checks at ~0.8 s, ~1.5 s and ~3 s
                try? await Task.sleep(for: .milliseconds(delay))
                guard !Task.isCancelled else { break }
                recheckDesktop(shown, reason: "check")
            }
            if let spaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver) }
            spaceObserver = nil
        }
    }

    private var settleTask: Task<Void, Never>?
    private var spaceObserver: (any NSObjectProtocol)?

    private func isStillHome(_ shown: NSPanel) -> Bool {
        shown === panel && !isAway && !model.isTucked
    }

    /// Not on the desktop in view (shown while the slide was still going): move it here.
    private func recheckDesktop(_ shown: NSPanel, reason: String) {
        guard isStillHome(shown) else {
            trace("desktop \(reason): not at home any more (away \(isAway), tucked \(model.isTucked))")
            return
        }
        guard !shown.isOnActiveSpace else {
            trace("desktop \(reason): on the current desktop, visible \(shown.isVisible)")
            return
        }
        bringToCurrentDesktop(shown, fading: false)
        trace("moved to the current desktop (\(reason)); on it now: \(shown.isOnActiveSpace)")
    }

    private func bringToCurrentDesktop(_ shown: NSPanel, fading: Bool) {
        shown.collectionBehavior.insert(.moveToActiveSpace)
        if fading {
            fadeIn(shown)
        } else {
            shown.orderOut(nil)
            shown.orderFrontRegardless()
        }
        shown.collectionBehavior.remove(.moveToActiveSpace)
    }

    private static var reducesMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// The companion turns into the card (`ChatMorph`), then a new one pops out at the pointer. The card is laid out first,
    /// out of sight: with an answer already in it that took up to 100 ms, and the companion had gone meanwhile.
    private func grow(_ panel: NSPanel) {
        morphing?.cancel()
        guard !Self.reducesMotion, !hostedInNotch else {
            giveCompanionBack()
            return fadeIn(panel)
        }
        panel.hasShadow = false  // the whole card's, round a triangle
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        (isPreparing, model.isGrown, model.holdsWords) = (true, false, true)
        morphing = Task { [weak self] in
            var last = CGSize.zero
            for _ in 0..<12 {  // 200 ms at most
                try? await Task.sleep(for: .milliseconds(16))
                guard !Task.isCancelled, let size = self?.model.cardSize else { return }
                if size.width > 0, size == last { break }
                last = size
            }
            guard let self else { return }
            isPreparing = false
            takeCompanion()
            panel.alphaValue = 1
            model.isGrown = true
            try? await Task.sleep(for: .milliseconds(280))
            guard !Task.isCancelled else { return }
            giveCompanionBack()
            try? await Task.sleep(for: .seconds(ChatMorph.opens) - .milliseconds(260))  // until it's out
            guard !Task.isCancelled else { return }
            model.holdsWords = false
            panel.hasShadow = true
            panel.invalidateShadow()
        }
    }

    /// The card turns back into the companion, which flies to the pointer. `done` always runs.
    private func fold(_ panel: NSPanel, then done: @escaping () -> Void) {
        morphing?.cancel()
        model.holdsWords = false
        if isPreparing {  // not seen yet: nothing to fold
            isPreparing = false
            return done()
        }
        let plain = Self.reducesMotion || hostedInNotch
        if plain { fadeOut(panel) } else {
            panel.hasShadow = false
            takeCompanion()
            model.isGrown = false
        }
        let spot = CGPoint(x: panel.frame.minX + model.companionSpot.x, y: panel.frame.maxY - model.companionSpot.y)
        let closes = model.isClosing
        morphing = Task { [weak self] in
            try? await Task.sleep(for: plain ? .milliseconds(200) : .seconds(ChatMorph.closes) + .milliseconds(20))
            // Cancelled, a closing window still goes; a tucked one is on its way back.
            guard !Task.isCancelled else { return closes ? done() : () }
            if let self, hasCompanion {
                hasCompanion = false
                companion?.land(spot)
            }
            done()
        }
    }

    private func takeCompanion() {
        guard let tone = companion?.leave() else { return model.companionTone = .idle }
        (model.companionTone, hasCompanion) = (tone, true)
    }

    private func giveCompanionBack() {
        guard hasCompanion else { return }
        hasCompanion = false
        companion?.spawn()
    }

    /// Fades the window in (window server) while SwiftUI grows the card.
    private func fadeIn(_ panel: NSPanel) {
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { model.isGrown = true }
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
        }
    }

    private func fadeOut(_ panel: NSPanel) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.16
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().alphaValue = 0
        }
    }

    /// Shrinks back into the companion, then goes.
    func close() {
        guard let closing = panel else { return }
        model.voice.cancel()  // its microphone goes with it
        aim(at: companionPoint?() ?? NSEvent.mouseLocation, in: closing.frame)
        model.isClosing = true
        panel = nil
        let close = { closing.orderOut(nil); closing.close() }
        if closing.isVisible { fold(closing, then: close) } else { close() }
    }

    private func closeNow() {
        isParked = false
        isAway = false
        morphing?.cancel()
        (isPreparing, model.isGrown, model.holdsWords) = (false, false, false)
        giveCompanionBack()
        model.isTucked = false
        panel?.orderOut(nil)
        panel?.close()
        panel = nil
    }

    /// Keeps the window exactly the card's size, growing downward from a fixed top edge.
    private func fitToCard() {
        guard let panel, model.cardSize.width > 0 else { return }
        let size = CGSize(width: model.cardSize.width.rounded(.up), height: model.cardSize.height.rounded(.up))
        guard size != panel.frame.size else { return }  // a resize forces a redraw: only when it changed
        let top = panel.frame.maxY
        panel.setFrame(CGRect(x: panel.frame.minX, y: top - size.height, width: size.width, height: size.height), display: true)
        keepOnScreen()
        if let origin, !model.isClosing { aim(at: origin, in: panel.frame) }
    }

    /// Puts the panel so the strip's symbol is on `point` (the companion's triangle), or as near as
    /// the screen lets the whole card be.
    private func alignLogo(to point: CGPoint) {
        place(topLeft: CGPoint(x: point.x - ChatView.logoCenter.x, y: point.y + ChatView.logoCenter.y))
        logAlignment()
    }

    /// Logs the companion's and the logo's real positions once the spring has settled.
    private func logAlignment() {
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard let self, let panel, !model.isTucked, let companion = companionPoint?() else { return }
            let logo = ChatView.logoCenter
            let shown = CGPoint(x: panel.frame.minX + logo.x, y: panel.frame.maxY - logo.y)
            Log.app.notice("""
                Chat logo at (\(Int(shown.x), privacy: .public), \(Int(shown.y), privacy: .public)), companion at \
                (\(Int(companion.x), privacy: .public), \(Int(companion.y), privacy: .public)): off by \
                (\(Int(shown.x - companion.x), privacy: .public), \(Int(shown.y - companion.y), privacy: .public)); \
                panel \(Int(panel.frame.width), privacy: .public)×\(Int(panel.frame.height), privacy: .public), \
                card \(Int(self.model.cardSize.width), privacy: .public)×\(Int(self.model.cardSize.height), privacy: .public)
                """)
        }
    }

    private func place(topLeft: CGPoint) {
        guard let panel else { return }
        panel.setFrameTopLeftPoint(topLeft)
        keepOnScreen()
    }

    /// Where in the card the companion at `point` turns into it, or the nearest place inside: the card is
    /// pushed back on screen near edges, and the pointer may be anywhere on closing.
    private func aim(at point: CGPoint, in frame: CGRect) {
        guard frame.width > 0, frame.height > 0 else { return }
        let room = CompanionTriangle.size
        model.companionSpot = CGPoint(x: min(max(point.x - frame.minX, room), frame.width - room),
                                      y: min(max(frame.maxY - point.y, room), frame.height - room))
    }

    private func keepOnScreen() {
        guard let panel else { return }
        let screen = NSScreen.screens.first { $0.frame.intersects(panel.frame) } ?? NSScreen.main
        guard let bounds = screen?.visibleFrame else { return }
        var frame = panel.frame
        frame.origin.x = min(max(frame.minX, bounds.minX), bounds.maxX - frame.width)
        frame.origin.y = min(max(frame.minY, bounds.minY), bounds.maxY - frame.height)
        if frame != panel.frame { panel.setFrame(frame, display: true) }
    }
}
