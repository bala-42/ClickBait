import AppKit
import ClickBaitCore
import ScreenCaptureKit
import SwiftUI

/// The switches that change what's on the screen (Toolbox's Switches, user's ask, 2026-12-28): Spotlight dims
/// all but the window in use, Key light glows round the edges, Present clears the screen to share it.
/// Off at every launch.
@MainActor @Observable
final class ScreenSwitches {
    static let shared = ScreenSwitches()
    private(set) var spotlight = false
    /// Spotlight is on its way: the next window clicked is the one.
    private(set) var choosing = false
    /// The companion's words while a window is chosen, and at each window Spotlight moves to (set by the app delegate).
    @ObservationIgnored var onChoosing: (Bool) -> Void = { _ in }
    @ObservationIgnored var onLit: () -> Void = {}
    /// The pointer rests on a dimmed window, one click from being the lit one; false when it leaves.
    @ObservationIgnored var onAiming: (Bool) -> Void = { _ in }
    @ObservationIgnored private var pointed: CGWindowID?
    @ObservationIgnored private var aiming = false
    @ObservationIgnored private var clicks: Any?
    @ObservationIgnored private var givingUp: Task<Void, Never>?
    private(set) var keyLight = false
    private(set) var presenting = false
    @ObservationIgnored private var dims: [NSPanel] = []
    @ObservationIgnored private var lights: [NSPanel] = []
    /// The window the dimming is under now.
    @ObservationIgnored private var lit: CGWindowID?
    /// The last window "locked in" was said for.
    @ObservationIgnored private var said: CGWindowID?
    @ObservationIgnored private var follower: Task<Void, Never>?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var putAway: [NSRunningApplication] = []
    @ObservationIgnored private var awake: NSObjectProtocol?
    /// Set while Present has the desktop icons hidden, so a crash doesn't leave them so.
    private static let hidIcons = "presentHidDesktopIcons"

    // MARK: Spotlight

    /// How long a click is waited for.
    private static let choosingTime = Duration.seconds(30)

    /// Off, or on once a window is clicked (user's ask, 2026-12-28).
    func toggleSpotlight() {
        if choosing { return stopChoosing() }
        guard spotlight else { return choose() }
        spotlight = false
        said = nil
        aim(at: nil)
        follower?.cancel()
        Self.close(dims)
        dims = []
    }

    private func choose() {
        choosing = true
        onChoosing(true)
        clicks = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
            MainActor.assumeIsolated {
                let point = NSEvent.mouseLocation, top = NSScreen.screens.first?.frame.maxY ?? 0
                // Not the menu bar, the Dock or the bare desktop: those keep it waiting.
                guard let self, NSScreen.screens.contains(where: { $0.visibleFrame.contains(point) }),
                      AXInspector.window(at: Point(x: point.x, y: top - point.y)) != nil else { return }
                self.stopChoosing()
                Task {
                    try? await Task.sleep(for: .milliseconds(150))  // the click brings its window forward first
                    self.startSpotlight()
                }
            }
        }
        givingUp = Task { [weak self] in
            try? await Task.sleep(for: Self.choosingTime)
            if !Task.isCancelled { self?.stopChoosing() }
        }
    }

    /// Chosen, or not after all (Esc, the switch again, no click).
    func stopChoosing() {
        guard choosing else { return }
        choosing = false
        if let clicks { NSEvent.removeMonitor(clicks) }
        clicks = nil
        givingUp?.cancel()
        onChoosing(false)
    }

    private func startSpotlight() {
        guard !spotlight else { return }
        spotlight = true
        watchScreens()
        makeDims()
        follower = Task { [weak self] in
            while !Task.isCancelled {
                self?.follow()
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
    }

    private func makeDims() {
        Self.close(dims)
        lit = nil
        dims = NSScreen.screens.map { screen in
            let panel = OverlayController.makePanel(frame: screen.frame)
            panel.level = .normal  // among the apps' windows, under the one in use
            panel.contentView = SeeThroughDim(frame: CGRect(origin: .zero, size: screen.frame.size))
            panel.alphaValue = 0
            return panel
        }
        showWallpaper()
    }

    /// The other windows look see-through (user's ask, 2026-12-31): macOS lets no app fade another's, so each screen's
    /// desktop picture is laid over them. It stays in memory. Without Screen Recording they only dim.
    private func showWallpaper() {
        guard CGPreflightScreenCaptureAccess() else { return }
        let views = zip(NSScreen.screens, dims).map { ($0, $1.contentView as? SeeThroughDim) }
        Task {
            guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true) else { return }
            // Under the desktop's icons.
            let backdrop = content.windows.filter { $0.windowLayer <= Int(CGWindowLevelForKey(.desktopWindow)) }
            for (screen, view) in views {
                guard let view, let display = content.displays.first(where: { $0.displayID == screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID }) else { continue }
                let shot = SCStreamConfiguration()
                (shot.width, shot.height) = (Int(screen.frame.width), Int(screen.frame.height))
                shot.showsCursor = false
                let filter = SCContentFilter(display: display, including: backdrop)
                guard let picture = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: shot) else {
                    Log.app.notice("Spotlight: no desktop picture, only dimming")
                    continue
                }
                view.show(picture)
            }
        }
    }

    /// The dimming sits right under the window in use, so it needs no moving as that window moves.
    private func follow() {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let front = Self.front(in: list, app: NSWorkspace.shared.frontmostApplication?.processIdentifier, own: getpid())?.window
        let under = NSEvent.pressedMouseButtons == 0 ? NSWindow.windowNumber(at: NSEvent.mouseLocation, belowWindowWithWindowNumber: 0) : 0
        aim(at: Self.dimmed(CGWindowID(clamping: under), behind: front, in: list, own: getpid()))
        guard front != lit else { return }
        lit = front
        for dim in dims {
            if let front { dim.order(.below, relativeTo: Int(front)) }
            Self.fade(dim, to: front == nil ? 0 : 1)
        }
        moved(to: front)
    }

    /// Said at every switch (user's ask, 2026-12-28), not on coming back to the same window from the desktop.
    func moved(to window: CGWindowID?) {
        guard let window, window != said else { return }
        said = window
        onLit()
    }

    /// The window under the pointer at each look: resting on one, a look apart, counts, not passing over it.
    func aim(at window: CGWindowID?) {
        if window != pointed {
            pointed = window
            if aiming { aiming = false; onAiming(false) }
        } else if window != nil, !aiming {
            aiming = true
            onAiming(true)
        }
    }

    /// `window` if it's another app window behind the lit one, so under the dimming.
    static func dimmed(_ window: CGWindowID, behind lit: CGWindowID?, in list: [[String: Any]], own: pid_t) -> CGWindowID? {
        guard let lit, let front = list.firstIndex(where: { $0[kCGWindowNumber as String] as? CGWindowID == lit }) else { return nil }
        return list[(front + 1)...].contains {
            $0[kCGWindowNumber as String] as? CGWindowID == window && $0[kCGWindowLayer as String] as? Int == 0 && $0[kCGWindowOwnerPID as String] as? pid_t != own
        } ? window : nil
    }

    /// The window in use and its app, from the window list (front to back). With Deckhand in front, the top one;
    /// nil when the app in front has none (the desktop clicked).
    static func front(in list: [[String: Any]], app: pid_t?, own: pid_t) -> (window: CGWindowID, app: pid_t)? {
        let windows = list.compactMap { info -> (window: CGWindowID, app: pid_t, named: Bool)? in
            guard (info[kCGWindowLayer as String] as? Int) == 0, (info[kCGWindowAlpha as String] as? Double) != 0,
                  let app = info[kCGWindowOwnerPID as String] as? pid_t, app != own,
                  let window = info[kCGWindowNumber as String] as? CGWindowID else { return nil }
            return (window, app, !((info[kCGWindowName as String] as? String) ?? "").isEmpty)
        }
        let its = app == nil || app == own ? windows : windows.filter { $0.app == app }
        // Browsers keep invisible, nameless helper windows in front.
        return (its.first(where: \.named) ?? its.first).map { ($0.window, $0.app) }
    }

    // MARK: Key light

    func toggleKeyLight() {
        keyLight.toggle()
        watchScreens()
        if keyLight { makeLights() } else { Self.close(lights); lights = [] }
    }

    private func makeLights() {
        Self.close(lights)
        lights = NSScreen.screens.map { screen in
            // Below the menu bar, whose words can be white.
            let area = CGRect(x: screen.frame.minX, y: screen.frame.minY, width: screen.frame.width, height: screen.visibleFrame.maxY - screen.frame.minY)
            let panel = OverlayController.makePanel(frame: area)
            panel.level = WindowLayers.guidance
            panel.contentView = NSHostingView(rootView: KeyLightGlow())
            panel.setFrame(area, display: true)
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            Self.fade(panel, to: 1)
            return panel
        }
    }

    // MARK: Present

    /// On: desktop icons hidden, every app but the one in use hidden, the Mac kept awake, and what Deckhand
    /// says unasked kept quiet (its callers check `presenting`). Off: all of it back.
    func togglePresent() {
        presenting.toggle()
        guard presenting else {
            if let awake { ProcessInfo.processInfo.endActivity(awake) }
            awake = nil
            putAway.forEach { $0.unhide() }
            putAway = []
            restoreIcons()
            return
        }
        awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Deckhand: Present")
        if MacSwitches.icons {
            UserDefaults.standard.set(true, forKey: Self.hidIcons)
            MacSwitches.icons = false
        }
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let keep = Self.front(in: list, app: front, own: getpid())?.app ?? front
        putAway = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && !$0.isHidden && $0.processIdentifier != keep && $0.processIdentifier != getpid()
        }
        putAway.forEach { $0.hide() }
    }

    /// Also at launch, after a crash while presenting.
    func restoreIcons() {
        guard UserDefaults.standard.bool(forKey: Self.hidIcons) else { return }
        MacSwitches.icons = true
        UserDefaults.standard.removeObject(forKey: Self.hidIcons)
    }

    /// Deckhand is quitting.
    func stop() {
        if presenting { togglePresent() }
    }

    // MARK: Screens

    /// The panels are on one desktop at a time (`OverlayController.makePanel`): brought along on a switch, made again for other screens.
    private func watchScreens() {
        guard observers.isEmpty else { return }
        observers = [
            NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.lights.forEach { $0.orderFrontRegardless() }
                    self.lit = nil
                    if self.spotlight { self.follow(); self.showWallpaper() }
                }
            },
            NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if self.spotlight { self.makeDims(); self.follow() }
                    if self.keyLight { self.makeLights() }
                }
            },
        ]
    }

    private static func fade(_ panel: NSPanel, to alpha: CGFloat, then done: (@MainActor @Sendable () -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.25
            panel.animator().alphaValue = alpha
        }, completionHandler: { MainActor.assumeIsolated { done?() } })
    }

    private static func close(_ panels: [NSPanel]) {
        for panel in panels { fade(panel, to: 0) { panel.orderOut(nil) } }
    }
}

/// Dark over whatever is under it, then the desktop's picture as well.
final class SeeThroughDim: NSView {
    private let picture = CALayer(), shade = CALayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        wantsLayer = true
        for part in [picture, shade] {
            part.frame = bounds
            part.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
            layer?.addSublayer(part)
        }
        picture.opacity = 0
        shade.backgroundColor = .black
        shade.opacity = 0.45
    }

    required init?(coder: NSCoder) { nil }

    func show(_ image: CGImage) {
        picture.contents = image
        picture.opacity = 0.6
        shade.opacity = 0.35
    }
}

/// A soft white frame, bright at the screen's edge.
struct KeyLightGlow: View {
    var body: some View {
        ZStack {
            Rectangle().strokeBorder(Color(hex: 0xFFFAF2), lineWidth: 110).blur(radius: 28)
            Rectangle().strokeBorder(Color(hex: 0xFFFAF2), lineWidth: 48)
        }
        .clipped()
        .accessibilityHidden(true)
    }
}
