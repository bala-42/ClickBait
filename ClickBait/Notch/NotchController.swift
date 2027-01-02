import AppKit
import ClickBaitCore
import SwiftUI

/// The notch panel (`NotchPanel` holds its states, the GIF's sizes and springs; `NotchView`
/// draws it): one small, non-activating window at the notch. Closed it's the notch; while music
/// plays it shows the artwork and a visualizer in its wings; the pointer swells it at once and
/// opens it 0.4 s later (or a click, a two-finger pull down, a file dragged onto it); Escape,
/// its collapse control, or a push up closes it. Leaving does not collapse an open panel. The window grows at once and shrinks only once the closing
/// spring has settled, so it never covers more of the menu bar than the black does. Nothing
/// polls while it's closed. Clean-room: no boring.notch code or assets.
@MainActor
final class NotchController {
    /// Passes two-finger scrolls on to the pull-down gesture before SwiftUI sees them.
    private final class PullHostingView<Content: View>: NSHostingView<Content> {
        var onScroll: ((NSEvent) -> Void)?
        override func scrollWheel(with event: NSEvent) {
            onScroll?(event)
            super.scrollWheel(with: event)
        }
        /// The first click acts (a square, the mark, ✕) even when the panel opened by hovering and
        /// isn't key yet; it used to be spent making the panel key (test drive, 2026-10-24).
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }

    private final class Panel: NSPanel {
        /// Only while open, so the note can be typed into; still never activates ClickBait.
        var takesKeyboard = false
        override var canBecomeKey: Bool { takesKeyboard }
        override var canBecomeMain: Bool { false }
        /// It belongs over the menu bar, at the notch: AppKit would push it down below it.
        override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    }

    /// The quick note, kept in `AppSettings`.
    @MainActor @Observable
    final class Note {
        var text: String { didSet { save(text); onEdit?(text) } }
        /// Told of each edit, and of Return with the line it's on; true when that was all of it (`PadController`).
        @ObservationIgnored var onEdit: ((String) -> Void)?
        @ObservationIgnored var onReturn: ((String, Bool, NoteTextBox) -> Bool)?
        /// Its text view while the shelf shows (`NoteTextView`): the bullet and checkbox
        /// buttons act on its caret, dictation types into it. Each screen's notch draws one: the open one's,
        /// not just the last made, which could be gone, and the buttons did nothing (user's report, 2027-01-02).
        var textView: NoteTextBox? {
            get {
                let shown = boxes.allObjects.filter { $0.window != nil }
                return shown.first { $0.window?.canBecomeKey == true } ?? (latest?.window == nil ? nil : latest) ?? shown.first ?? latest
            }
            set {
                latest = newValue
                if let newValue { boxes.add(newValue) }
            }
        }
        @ObservationIgnored private weak var latest: NoteTextBox?
        @ObservationIgnored private let boxes = NSHashTable<NoteTextBox>.weakObjects()
        /// The note has the cursor: dictation goes into it.
        var isTyping: Bool {
            guard let textView, let window = textView.window else { return false }
            return window.isKeyWindow && window.firstResponder === textView
        }
        @ObservationIgnored private let save: (String) -> Void
        init(text: String, save: @escaping (String) -> Void) {
            self.text = text
            self.save = save
        }
    }

    @MainActor @Observable
    final class Model {
        var state: NotchPanel.State = .hidden
        var notch: Rect?
        /// A countdown is running, or has just ended: the folded notch reaches out a little to show it.
        var activity = false
        /// The timer just ended: the notch glows ruby, folded or open, until the alarm's Stop
        /// (user's asks, 2026-11-02). Set through `ringAlarm()`.
        var alarm = false
        /// The light from behind: the open card, or the folded notch (`NotchGlow`).
        var backlight: Color?
        /// The HUD while it shows: the level (0…1), whether muted, and whether it's the
        /// brightness sky (else the volume's Pac-Man).
        var hud: (level: Double, muted: Bool, sky: Bool)?
        var tab: Tab = .home {
            // A window being watched shows at once; its back arrow goes to Monitor's front.
            didSet {
                guard tab != oldValue else { return }
                if state == .expanded, !still { SoundCues.play(.slide) }
                tool = tab == .monitor && MonitorModel.shared.live ? .watch : nil
            }
        }
        enum Tab: Hashable {
            case home, ask, shelf, settings, mirror, music, monitor, toolbox
            /// A background job's card, past Manager while it lasts.
            case job(UUID)
        }
        /// The dock's jobs, newest first (`jobsChanged`), and what their cards' buttons do
        /// (set by the app delegate).
        var jobs: [BackgroundJobs.Entry] = []
        var goToJob: @MainActor (UUID) -> Void = { _ in }
        var removeJob: @MainActor (UUID) -> Void = { _ in }
        var askJob: @MainActor (UUID, String) -> Void = { _, _ in }
        var seenJob: @MainActor (UUID) -> Void = { _ in }
        /// "Show me" on a walkthrough planned in Lookup (set by the app delegate).
        var walk: @MainActor (PendingWalkthrough) -> Void = { _ in }
        /// Files dropped on Lookup, asked about there (set by the app delegate).
        var askAbout: @MainActor ([URL]) -> Void = { _ in }
        /// Something's dragged over Lookup's open card.
        var dropsToAsk = false
        func drop(toAsk board: NSPasteboard) -> Bool {
            ShelfDrop.drop(board, into: nil) { [weak self] files in if !files.isEmpty { self?.askAbout(files) } }
        }
        /// Goes to a card from a swipe or a dot (set by the controller).
        var browse: @MainActor (Tab) -> Void = { _ in }
        /// Drawn already laid out (renders).
        @ObservationIgnored var still = false
        /// What the open card shows in place of its front page.
        enum Tool: Equatable { case main, watch, storage, week, kit(ToolCard), fan(ToolGroup) }
        var tool: Tool? {
            // Into Lookup's chat is a bubble instead (`NotchChat.send`).
            didSet {
                if tool != oldValue { draw() }
                guard tool != oldValue, state == .expanded, !still, tab != .ask || tool == nil else { return }
                if case .fan(let group) = tool, oldValue == nil { deal(group); return }
                if case .fan = tool { SoundCues.play(.turnBack); return }
                if tool == .week || oldValue == .week { return }  // only dragging sounds there (user's ask, 2026-12-30)
                SoundCues.play(tool == nil ? .turnBack : .turn)
            }
        }
        /// The tile or note under the pointer or the arrow keys, and whether the microphone is muted (`ToolGallery`, `ToolFan`).
        var picked: ToolSpot? {
            // The lined page slides out from behind that note.
            didSet {
                guard picked != oldValue, case .tool = picked, case .fan = tool, state == .expanded, !still, !drawing else { return }
                SoundCues.play(.takeOut)
            }
        }
        /// The notes are out and their drawings aren't finished: no lined page yet (user's ask, 2026-12-27).
        private(set) var drawing = false
        @ObservationIgnored private var drawTask: Task<Void, Never>?
        private func draw() {
            drawTask?.cancel()
            guard case .fan(let group) = tool, !still, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { drawing = false; return }
            drawing = true
            drawTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(NoteLayout.drawn(group.tools.count)))
                guard !Task.isCancelled, let self else { return }
                drawing = false
                if case .tool = picked, state == .expanded { SoundCues.play(.takeOut) }  // the pointer was resting there
            }
        }
        /// A sound for each note as it comes out (`ToolFan` has the same delays); they overlap.
        private func deal(_ group: ToolGroup) {
            guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return SoundCues.play(.deal) }
            for card in group.tools {
                let turn = NoteLayout.place(card).turn
                Task { [weak self] in
                    try? await Task.sleep(for: .seconds(turn * NoteLayout.apart))
                    if self?.tool == .fan(group) { SoundCues.play(.deal, step: Int(turn)) }
                }
            }
        }
        var micMuted = false
        /// A card is open in the middle, the others fanned out beside it (`DeckFan`).
        var onStage: Bool { showsDeck }
        /// Opened by hand (not the morning greeting or the prompter): its panel is dotted (`NightDots`).
        var darkens: Bool { state == .expanded && morning == nil && NotchController.prompter == nil }
        /// A size of its own for this tab and page (the morning's), else nil: its content's
        /// measured height (`fitted`) under the header, its fixed size until measured and as a
        /// ceiling (lists scroll inside it) — every page sized to its content (user's ask, 2026-11-02).
        var pageSize: (width: Double, height: Double)? { onStage ? DeckLayout.size : cardSize }
        /// A page's own size.
        var cardSize: (width: Double, height: Double)? {
            let most: (width: Double, height: Double)
            switch tab {
            case .home where morning != nil: most = (420, 220)
            default: return nil
            }
            guard let content = fitted[pageKey] else { return (most.width + 2 * Self.edge, most.height + Self.sheet) }
            return (most.width + 2 * Self.edge, min(most.height, Self.chrome + content) + Self.sheet)
        }
        /// A narrow open notch (the morning greeting): the camera sits over the middle
        /// of the header, so it holds only the mark and ✕ (user's reports, 2026-11-02).
        var compactHeader: Bool { morning != nil || (pageSize?.width ?? 640) < 560 }
        /// The open notch around a page: 8 top, the 36 header, 12 bottom.
        static let chrome = 8.0 + 36 + 12
        /// The black around the sheet, and what the sheet adds to a page's height under the camera.
        static let edge = 12.0, sheet = 56.0
        /// Each page's measured content height (by `pageKey`), kept so it opens at it next time.
        var fitted: [String: Double] = [:]
        var pageKey: String { tab == .home && morning != nil ? "morning" : "\(tab)" }
        /// A page's content measured, by its key (set by the controller: it re-fits the window).
        var fitPage: @MainActor (String, Double) -> Void = { _, _ in }
        /// The mark's mood, read from the companion (set by the app delegate).
        var mood: @MainActor () -> MarkMood = { .idle }
        /// The morning greeting, typed out in a narrow open notch (user's ask, 2026-11-02).
        var morning: String?
        /// Sends what's in Lookup's field; the card turns into the chat.
        func ask() {
            guard chat.hasAsk, !chat.isBusy else { return }
            if chat.send() { tool = .main }
        }
        /// Typing in the panel (the ask field, the shelf's note): the pointer leaving doesn't fold it.
        var editing = false
        /// The worst thing wrong right now (`HealthLadder`), read each time the panel opens (set by the app delegate).
        var checkHealth: @MainActor () async -> HealthLadder.Item? = { nil }
        var health: HealthLadder.Item?
        /// The menu bar's menu, whose every item Settings also offers (set by the app delegate).
        @ObservationIgnored weak var menuBar: StatusBarController?
        /// Settings' Permissions page (set by the app delegate).
        @ObservationIgnored weak var permissions: PermissionsManager?
        /// The page Settings opens on.
        var settingsPage: SettingsPage = .general

        /// Lookup's chat (set by the app delegate).
        var chat = ChatModel()
        /// Re-fits the window to the shape (set by the controller).
        var onResize: @MainActor () -> Void = {}
        /// The notch folded on its conversation: the app delegate ends it.
        var onChatEnd: @MainActor () -> Void = {}
        /// Lookup has a conversation: it stays open until ✕ or Esc.
        var showsChat: Bool { tab == .ask && !chat.messages.isEmpty }
        /// The display whose folded handle the pointer is exactly on, while the companion's circle
        /// goes round: the handle shows only then (user's ask, 2026-12-26).
        var holding: UInt32?
        /// Told when that starts and stops (the app delegate shows the circle).
        var onHold: @MainActor (Bool) -> Void = { _ in }
        /// The pointer is near the notch: the clear window makes room (`makeRoom`).
        var nearNotch = false
        /// The display it's near the notch of.
        var nearDisplay: UInt32?
        /// The display the notch is open on (open, a HUD); every other display's panel
        /// stays folded (user's ask, 2026-10-24: it opened on both monitors). Nil: one display.
        var activeDisplay: UInt32?
        /// The countdown shows on the display the notch was last used on.
        func counts(on display: UInt32?) -> Bool { activity && (activeDisplay == nil || display == nil || activeDisplay == display) }
        /// Open and done moving: the open panel's own animations run only then (`notchLive`).
        var settled = false
        /// Closing: the panel and its card stay as they were until they're back in the notch.
        var folding = false
        /// The ⓘ shortcuts card hangs over the panel.
        var showsKeys = false
        /// The side card under the pointer.
        var hovered: Tab?
        /// A card is on its way to the middle: only its frame is drawn, its page is built once it's there
        /// (building it on the way froze the slide 100-184 ms a card, 2026-12-26).
        var sliding = false

        /// Each card's front page as it last was (`pictureWhenStill`): shown while the card slides in, until the live page is there.
        @ObservationIgnored var pictures: [Tab: NSImage] = [:]

        /// The open card is on something its front page opened: ✕ is a back arrow there, and Esc goes back too.
        var goesBack: Bool {
            guard onStage, tool != nil else { return false }
            return tool == .week || ![.home, .shelf, .music].contains(tab)
        }
        func goBack() {
            editing = false
            if tab == .toolbox { toolBack() } else { tool = nil }
        }

        /// Typing, in Settings, the mirror or a conversation: only Esc, ✕ or a click elsewhere folds it.
        /// Open until ✕ or Esc, not folded when the pointer leaves: the shelf too (user's ask,
        /// 2026-10-25), so files can be dragged in and out at leisure.
        var holdsOpen: Bool {
            editing || [.settings, .mirror, .monitor, .shelf, .toolbox].contains(tab) || showsChat || tool == .week
        }
        let note: Note
        init(note: Note) { self.note = note }
    }

    let model: Model
    private let settings: AppSettings
    private let speech: SpeechModelManager
    private let speaker: Speaker
    private let searxng: SearXNGStatus
    let music = MusicBridge()
    let shelf = ShelfStore()
    private var panels: [UInt32: Panel] = [:]
    /// The round buttons beside the open notch (settings, volume).
    private var pointerInside = false
    private var holdTask: Task<Void, Never>?
    private var pointerMonitors: [Any] = []
    private var hudTask: Task<Void, Never>?
    private var foldTask: Task<Void, Never>?
    private var settleTask: Task<Void, Never>?
    private var slideTask: Task<Void, Never>?
    private var frameTasks: [UInt32: Task<Void, Never>] = [:]
    /// Each panel's settled frame: its window is briefly bigger while the shape springs.
    private var targets: [UInt32: CGRect] = [:]
    private var pull = PullGesture()
    private var swipe = SwipeGesture()
    private var lastWheel = 0.0
    private var escapeMonitors: [Any] = []
    private var observers: [NSObjectProtocol] = []

    /// Where the notch is on screen now, each display's (cards keep clear of it).
    var visibleFrames: [CGRect] { panels.values.filter(\.isVisible).map(\.frame) }

    private var primaryPanel: Panel? {
        if let screen = Self.screen, let id = Self.displayID(screen), let panel = panels[id] { return panel }
        return panels.values.first
    }

    init(settings: AppSettings, speech: SpeechModelManager, speaker: Speaker) {
        self.settings = settings
        self.speech = speech
        self.speaker = speaker
        searxng = SearXNGStatus(fetcher: settings.web)
        model = Model(note: Note(text: settings.notchNote, save: { [weak settings] in settings?.notchNote = $0 }))
        StudioModel.shared.foldNotch = { [weak self] in self?.apply(.escape) }
        StudioModel.shared.notchChanged = { [weak self] in self?.prompterChanged() }
        model.browse = { [weak self] in self?.browse(to: $0) }
        model.fitPage = { [weak self] key, height in
            guard let self else { return }
            // On the 4 pt grid, and only a real change re-fits (no loop on sub-point jitter).
            let snapped = (height / 4).rounded(.up) * 4
            guard model.fitted[key] != snapped else { return }
            model.fitted[key] = snapped
            Log.app.notice("Notch page fitted: \(key, privacy: .public) → \(Int(snapped), privacy: .public) pt of content")
            if key == model.pageKey { place() }
        }
        // File actions can work on the shelf's selected files, and put what they make on it.
        FileActions.shelfSelection = { [weak self] in
            guard let self else { return [] }
            return shelf.files.filter { shelf.selectedFiles.contains($0) }
        }
        FileActions.addToShelf = { [weak self] urls in self?.shelf.add(urls) }
        music.spotifyArtworkAllowed = { [weak settings] in
            guard let settings else { return false }
            return settings.spotifyArtworkAlways || settings.internet.isOn
        }
        music.youtubeArtworkAllowed = { [weak settings] in
            guard let settings else { return false }
            return settings.youtubeThumbnailsAlways || settings.internet.isOn
        }
        NotchTimerClock.shared.onRunning = { [weak self] in self?.timerChanged() }
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                                                 object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensChanged() }
        })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                                                            object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.place() }
        })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification,
                                                                            object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.place() }
        })
    }

    func start() {
        WindowLayers.check()
        model.onResize = { [weak self] in self?.place() }
        shelf.airDrop.anchor = { [weak self] in self?.primaryPanel }
        ShelfDrop.internetOn = { [weak self] in self?.settings.internet.isOn ?? false }
        PageSaver.shared.internet = settings.internet
        PageSaver.shared.keep(on: shelf)
        watchPointer()
        apply(.enabled(settings.notchPanelEnabled))
        // The screen's real shape can arrive after launch.
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1))
            self?.place()
        }
    }

    /// The morning greeting: the notch opens narrow on Home and types it out, then folds once
    /// it's been read (unless the pointer is on it). The notch in use: it waits until it folds.
    func showMorning(_ text: String) -> Bool {
        guard model.state == .collapsed else {
            pendingMorning = text
            return true
        }
        Log.app.notice("Morning greeting shown")
        model.tab = .home
        model.morning = text
        apply(.clicked)
        place()
        let reading = Double(text.count) * MorningCard.perCharacter + 9
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(reading))
            guard let self, model.morning == text else { return }
            if model.state == .expanded, !pointerInside { apply(.escape) }
        }
        return true
    }

    /// Folds right down while the companion points, so the panel never hides what it points at
    /// in the menu bar or the top of a window.
    func makeRoom() {
        if model.state == .expanded { apply(.escape) }
    }

    func setEnabled(_ enabled: Bool) {
        settings.notchPanelEnabled = enabled
        apply(.enabled(enabled))
    }

    // MARK: State

    /// Prompting in the notch: its size (with the cue list when open), else nil.
    static var prompter: (width: Double, height: Double)? {
        let studio = StudioModel.shared
        guard studio.inNotch else { return nil }
        return (Double(studio.size.width), Double(studio.size.height + PrompterController.below(studio)))
    }

    /// Studio started or stopped prompting, or resized it: the notch springs to the new shape
    /// (always hidden from screen sharing, as the floating prompter; `makePanel`).
    private func prompterChanged() {
        let inNotch = StudioModel.shared.inNotch
        if inNotch, model.tab == .mirror { model.tool = .main }  // stopping goes back to it
        if inNotch, model.state != .expanded {
            model.tab = .mirror
            model.tool = .main
            apply(.clicked)
        }
        // On the screen with the camera, whatever screen the pointer is on: it opened on the
        // external display (the main one here), under its menu bar (user's report, 2026-11-01).
        if inNotch, let camera = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }).flatMap(Self.displayID) {
            model.activeDisplay = camera
        }
        place()
    }

    private func apply(_ event: NotchPanel.Event) {
        let before = model.state
        var event = event
        // Cleaning: the notch stays open on its card until Done (its ✕ and Esc don't fold it).
        if CleaningMode.shared.on, before == .expanded, case .escape = event { return }
        if case .enabled(true) = event, NSScreen.screens.isEmpty { event = .displayAvailable(false) }
        let after = NotchPanel.next(before, on: event)
        guard after != before else { return }
        // Prompting in the notch: nothing folds it (Esc in another app, the companion making
        // room, a swipe, the pointer leaving) — only the prompter's own ✕ or Stop.
        if StudioModel.shared.inNotch, after != .expanded, before == .expanded { return }
        #if DEBUG
        primaryPanel?.contentView.map { NotchFrameProbe.measure($0, label: "\(before) → \(after)") }
        #endif
        // Opening from folded: on the display the pointer is on; it stays there until it folds.
        if before == .collapsed || before == .hidden, !StudioModel.shared.inNotch { model.activeDisplay = Self.displayUnderPointer() }
        // Something's being worked on, or is ready and not looked at yet: its card is in front.
        if after == .expanded, before != .expanded, model.onStage, model.tab == .home, let job = model.jobs.first(where: { !$0.seen }) {
            model.tab = .job(job.id)
        }
        // The alarm is ringing: its Stop is in front. Opened from the countdown: its clock is.
        if after == .expanded, model.alarm || before == .collapsed && model.activity && model.tab == .home {
            model.tab = .toolbox
            model.tool = .kit(.timer)
        }
        fold(before == .expanded && after == .collapsed)
        model.state = after
        if after == .expanded { SoundCues.play(.fan) } else if before == .expanded { SoundCues.play(.gather) }
        if after == .expanded { NotificationCenter.default.post(name: .clickBaitNotchShown, object: nil) }  // setup's notch step
        if after != .expanded { model.morning = nil; model.editing = false; model.showsKeys = false }
        if after == .hidden { backToHome() }
        if after == .collapsed, let text = pendingMorning {
            pendingMorning = nil
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(1.5))
                _ = self?.showMorning(text)
            }
        }
        Log.app.debug("Notch: \(String(describing: before), privacy: .public) → \(String(describing: after), privacy: .public)")
        model.settled = false
        settleTask?.cancel()
        if after == .expanded {
            // The music check, the model's health and the panel's own animations wait until the
            // shape has finished growing: in the same frames they made opening drop frames.
            settleTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(700))
                guard !Task.isCancelled, let self, model.state == .expanded else { return }
                model.settled = true
                pictureWhenStill()
                music.refresh()
                music.follow(true)
                model.health = await model.checkHealth()
            }
            watchEscape(true)
        } else if before == .expanded {
            music.follow(false)
            watchEscape(false)
            // The open panel stays built (hidden) now: a recording in its Ask card stops with it.
            if model.tab == .ask || model.tool == .week { model.chat.voice.cancel() }
        }
        place()
        // Just closed: the pointer has to come onto the handle afresh to open it again.
        if after == .collapsed { holdTask?.cancel(); hold(nil) } else { pointerChanged() }
    }

    /// Closing goes back the way it opened, so the card open stays the one shown until it's in, and in
    /// front for `remembers` after that. Going Home as it arrived built Home's page in the motion's last
    /// frames: 81 of 178 folds froze 40 ms or more there (2026-12-29).
    private func fold(_ folding: Bool) {
        foldTask?.cancel()
        model.folding = folding && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        guard folding else { return }
        foldTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(NotchPanel.foldTime))
            guard !Task.isCancelled, let self else { return }
            model.folding = false
            try? await Task.sleep(for: .seconds(Self.motionSettles - NotchPanel.foldTime))
            guard !Task.isCancelled else { return }
            // Never kept on out of sight: the camera, the live view.
            if [.mirror, .monitor].contains(model.tab) { model.tool = nil }
            try? await Task.sleep(for: Self.remembers)
            guard !Task.isCancelled else { return }
            backToHome()
        }
    }
    /// Opened again this soon, the notch is still on the card it was left on (user's ask, 2026-12-29).
    static let remembers = Duration.seconds(10)

    /// Home is in front next time.
    private func backToHome() {
        if [.settings, .mirror, .music, .monitor, .toolbox].contains(model.tab) { model.tab = .home }
        if case .job = model.tab { model.tab = .home }
        model.tool = nil
    }

    /// The timer is done: the notch lights ruby, folded or open, on Toolbox's Timer, and the alarm
    /// rings on, like a phone's, until its Stop or 2 minutes pass (user's asks, 2026-11-02).
    func ringAlarm() {
        model.alarm = true
        model.editing = false
        model.tab = .toolbox
        model.tool = .kit(.timer)
        NotchTimerClock.shared.ringing = true
        NotchTimerClock.shared.onStopAlarm = { [weak self] in self?.stopAlarm() }
        place()
        light(NotchGlow.ruby)
        TimerSounds.startAlarm()
        alarmTask?.cancel()
        alarmTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(120))
            guard !Task.isCancelled else { return }
            self?.stopAlarm()
        }
    }

    #if DEBUG
    /// Opens Toolbox, or a tile or tool in it, from a live test (`org.clickbait.debug.page`).
    func debugOpen(page: String?) {
        model.tab = .toolbox
        apply(.clicked)
        model.tool = page.flatMap { page in ToolCard(rawValue: page).map { .kit($0) } ?? ToolGroup(rawValue: page).map { .fan($0) } }
        place()
    }

    /// Opens on Home, or clicks the live panel at "x,y" (points from its top centre) through its own
    /// event path, types "type:words" and Return, or saves what it draws now to "/a/path.png" (`org.clickbait.debug.live`).
    func debugLive(_ order: String) {
        guard let panel = activePanel ?? primaryPanel, let view = panel.contentView else { return }
        if order == "open" {
            model.editing = true  // before it opens: the pointer is elsewhere
            model.tab = .home
            apply(.clicked)
        } else if order == "settings" {
            (model.settingsPage, model.tab) = (.permissions, .settings)
            place()
        } else if order.hasPrefix("/") {
            guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: order))
        } else if order.hasPrefix("shot:") {
            // This window as it really is on the screen: "/a/path.png" draws it afresh, which can differ.
            typealias Shot = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
            guard let found = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return }
            let shot = unsafeBitCast(found, to: Shot.self), path = String(order.dropFirst(5)), number = UInt32(panel.windowNumber)
            panel.sharingType = .readOnly
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(120))
                let image = shot(.null, 8, number, 1)?.takeRetainedValue()
                panel.sharingType = .none
                if let image { try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path)) }
            }
            return
        } else if order.hasPrefix("type:") {
            // Into whatever has the cursor, then Return.
            guard let field = panel.firstResponder as? NSTextView else { return }
            field.insertText(String(order.dropFirst(5)), replacementRange: field.selectedRange())
            field.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        } else if order != "close" {
            let at = order.split(separator: ",").compactMap { Double($0) }
            guard at.count == 2 else { return }
            let point = NSPoint(x: panel.frame.width / 2 + at[0], y: panel.frame.height - at[1])
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                guard let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                     windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { continue }
                NSApp.postEvent(event, atStart: false)
            }
        }
        if order == "close" {
            model.editing = false
            apply(.escape)
        } else {
            Task { try? await Task.sleep(for: .milliseconds(80)); model.editing = true }  // held open while the pointer is elsewhere
        }
        let typing = (panel.firstResponder as? NSTextView)?.isFieldEditor == true
        Log.app.notice("Debug live: key \(panel.isKeyWindow, privacy: .public), in a field \(typing, privacy: .public), editing \(self.model.editing, privacy: .public), busy \(self.model.chat.isBusy, privacy: .public), messages \(self.model.chat.messages.count, privacy: .public)")
        Log.app.notice("Debug live: \(order, privacy: .public) → \(String(describing: self.model.state), privacy: .public) \(String(describing: self.model.tab), privacy: .public) \(String(describing: self.model.tool), privacy: .public), panel \(NSStringFromRect(panel.frame), privacy: .public)")
    }
    #endif

    func stopAlarm() {
        guard model.alarm else { return }
        alarmTask?.cancel()
        TimerSounds.stopAlarm()
        NotchTimerClock.shared.ringing = false
        model.alarm = false
        light(nil)
    }

    private var alarmTask: Task<Void, Never>?
    /// The morning greeting, waiting for the notch to be free.
    private var pendingMorning: String?
    // MARK: Window

    /// The built-in display (with the notch), else the main one.
    private static var screen: NSScreen? {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 }
            ?? NSScreen.screens.first { CGDisplayIsBuiltin(($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0) != 0 }
            ?? NSScreen.screens.first
    }

    private static func rect(_ frame: CGRect) -> Rect {
        Rect(x: frame.minX, y: frame.minY, width: frame.width, height: frame.height)
    }

    /// While the menu bar is hidden (a full-screen app's desktop) macOS reports no notch at all
    /// — inset 0, no side areas, to every process (measured 2026-10-14) — though the camera
    /// housing is still there; so the notch last seen on this display, at this size, is used.
    private static func notch(on screen: NSScreen) -> Rect? {
        let display = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.intValue ?? 0
        let key = "notch.lastSeen.\(display).\(Int(screen.frame.width))x\(Int(screen.frame.height))"
        if let seen = NotchPanel.notch(screen: rect(screen.frame), topInset: screen.safeAreaInsets.top,
                                       leftArea: screen.auxiliaryTopLeftArea.map(rect), rightArea: screen.auxiliaryTopRightArea.map(rect)) {
            UserDefaults.standard.set([seen.x, seen.y, seen.width, seen.height], forKey: key)
            return seen
        }
        guard let saved = UserDefaults.standard.array(forKey: key) as? [Double], saved.count == 4 else { return nil }
        return Rect(x: saved[0], y: saved[1], width: saved[2], height: saved[3])
    }

    /// The window for where things are now. Growing: at once, then the shape springs out inside
    /// it. Shrinking: the shape springs in first; the window follows once it has settled.
    /// A display plugged in or out (user's report, 2026-11-04: the notch out of place after
    /// unplugging a monitor): a display that's gone stops being the active one, and the notch is
    /// placed again now and twice more as macOS settles the screens' new frames (the laptop's
    /// origin moves when the monitor that was the main one goes).
    private func screensChanged() {
        let present = Set(NSScreen.screens.compactMap(Self.displayID))
        if let active = model.activeDisplay, !present.contains(active) { model.activeDisplay = nil }
        Log.app.notice("Screens changed: \(present.count, privacy: .public) display(s)")
        place()
        Task { @MainActor [weak self] in
            for delay in [0.5, 1.5] {
                try? await Task.sleep(for: .seconds(delay))
                self?.place()
            }
        }
    }

    private func place() {
        let screens = NSScreen.screens
        guard !screens.isEmpty else {
            apply(.displayAvailable(false))
            return
        }
        let primary = Self.screen ?? screens[0]
        model.notch = Self.notch(on: primary)
        let connectedIDs = Set(screens.compactMap(Self.displayID))
        for displayID in panels.keys.filter({ !connectedIDs.contains($0) }) {
            frameTasks.removeValue(forKey: displayID)?.cancel()
            panels.removeValue(forKey: displayID)?.orderOut(nil)
            targets.removeValue(forKey: displayID)
        }
        for screen in screens {
            // Only the active display opens (or shows a HUD); the others stay folded.
            let here = Self.displayID(screen).map(isActive) ?? true
            let state = here ? model.state : .collapsed
            // The ruby alarm takes the HUD's shape: a band under the camera too, so the notch
            // itself lights, not only its wings (user's ask, 2026-11-02).
            let hud = here && model.hud != nil
            let activity = model.counts(on: Self.displayID(screen))
            guard let displayID = Self.displayID(screen),
                  let notch = Self.notch(on: screen),
                  let frame = NotchPanel.frame(state, screen: Self.rect(screen.frame),
                                               notch: notch, activity: activity, hud: hud,
                                               shelf: model.tab == .shelf, settings: model.tab == .settings,
                                               mirror: model.tab == .mirror, chat: model.showsChat, prompter: Self.prompter ?? model.pageSize) else {
                // Displays without a physical notch still receive the same centered panel.
                guard let displayID = Self.displayID(screen),
                      let frame = NotchPanel.frame(state, screen: Self.rect(screen.frame),
                                                   notch: nil, activity: activity, hud: hud,
                                                   shelf: model.tab == .shelf, settings: model.tab == .settings,
                                                   mirror: model.tab == .mirror, chat: model.showsChat, prompter: Self.prompter ?? model.pageSize) else { continue }
                positionPanel(frame, notch: nil, displayID: displayID)
                continue
            }
            positionPanel(frame, notch: notch, displayID: displayID)
        }
        // Open, the light is behind the card, drawn in the panel (`OpenNotch`).
        if let color = model.backlight, model.state == .collapsed, let panel = activePanel, let shape = targets.first(where: { panels[$0.key] === panel })?.value {
            glow.light(color, behind: panel, at: shape)
        } else { glow.dim() }
    }

    /// The light from behind the notch: the timer's alarm, a Pomodoro phase's end.
    private let glow = NotchGlow()
    private var activePanel: Panel? {
        (model.activeDisplay ?? NSScreen.main.flatMap(Self.displayID)).flatMap { panels[$0] } ?? primaryPanel
    }

    /// Pomodoro's calm light behind the notch for a moment, as its chime plays (user's ask, 2026-11-04).
    func glowCalmly() {
        guard !model.alarm else { return }
        light(NotchGlow.calm, for: 12)
    }

    private var lightTask: Task<Void, Never>?
    private func light(_ color: Color?, for seconds: Double? = nil) {
        lightTask?.cancel()
        model.backlight = color
        countdownChanged()
        guard let seconds else { return }
        lightTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { self?.light(nil) }
        }
    }

    /// Started, the timer folds the notch, which stays a little open with the time left (user's ask, 2026-12-28).
    private func timerChanged() {
        countdownChanged()
        guard NotchTimerClock.shared.counting else { return }
        model.editing = false
        apply(.escape)
    }

    private func countdownChanged() {
        model.activity = NotchTimerClock.shared.counting || model.backlight != nil
        place()
    }

    /// Folded, with the pointer coming near: the clear window grows to the open size now, so a
    /// click only grows the shape. Resizing it in the motion's first frames dropped 2–4 frames
    /// each open (frame probe, 2026-10-25). Clear pixels let clicks through; `targets` (what
    /// counts as on the notch) stays the folded frame.
    private func makeRoom(_ near: Bool) {
        guard model.state == .collapsed, model.hud == nil else { return }
        for screen in NSScreen.screens {
            guard let displayID = Self.displayID(screen), let panel = panels[displayID], let target = targets[displayID],
                  frameTasks[displayID] == nil || frameTasks[displayID]?.isCancelled == true || !near else { continue }
            var room = target
            if near, let open = NotchPanel.frame(.expanded, screen: Self.rect(screen.frame),
                                                 notch: Self.notch(on: screen), activity: model.activity, hud: false,
                                                 shelf: model.tab == .shelf, settings: model.tab == .settings,
                                                 mirror: model.tab == .mirror, chat: model.showsChat, prompter: Self.prompter ?? model.pageSize) {
                let width = max(open.width, target.width) * 1.12, height = max(open.height, target.height) * 1.12
                room = CGRect(x: target.midX - width / 2, y: target.maxY - height, width: width, height: height)
            }
            if panel.frame != room { panel.setFrame(room, display: false) }
        }
    }

    /// Whether this display is the one the notch is open on (always, while folded).
    private func isActive(_ displayID: UInt32) -> Bool {
        model.state == .collapsed && model.hud == nil || model.activeDisplay == nil || model.activeDisplay == displayID
    }

    /// The display under the pointer, else the notch's own.
    private static func displayUnderPointer() -> UInt32? {
        let mouse = NSEvent.mouseLocation
        return (NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? screen).flatMap(displayID)
    }

    private static func displayID(_ screen: NSScreen) -> UInt32? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    private func positionPanel(_ frame: Rect, notch: Rect?, displayID: UInt32) {
        let target = CGRect(x: frame.x, y: frame.y, width: frame.width, height: frame.height)
        let panel = panels[displayID] ?? makePanel(target, notch: notch, displayID: displayID)
        panels[displayID] = panel
        // Only the open one: with a second screen, its folded notch could take the keyboard instead, and the
        // chat's cursor blinked without a key reaching it (user, 2027-01-02: "should not have to click to reply").
        panel.takesKeyboard = model.state == .expanded && isActive(displayID)
        // macOS can drop `.canJoinAllSpaces` when a window is reordered, stranding it on one
        // Space; set it again on every placement (adapted from Sentient OS, AGPL-3.0).
        panel.collectionBehavior = Self.collectionBehavior
        if !panel.isVisible {
            panel.setFrame(target, display: true)
            // A test's notch opened over the user's screen, a made-up picture in its Lookup (their report, 2026-12-28).
            if !AppDelegate.isHostingTests { panel.orderFrontRegardless() }
        }
        if !panel.takesKeyboard, panel.isKeyWindow { panel.resignKey() }
        // Folded, the island is only a small see-through handle (`NotchView`), so it stays
        // visible everywhere (it used to fade out where its black block covered a page).
        let alpha: CGFloat = 1
        if panel.alphaValue != alpha {
            NSAnimationContext.runAnimationGroup { $0.duration = alpha == 0 ? 0.3 : 0.15; panel.animator().alphaValue = alpha }
        }
        frameTasks[displayID]?.cancel()
        targets[displayID] = target
        let current = panel.frame
        guard current != target else { return }
        // Dragging the prompter's edges: exactly the new frame, at once (the jump-and-settle
        // below, made for the opening spring, fought every step of a drag).
        if StudioModel.shared.resizing {
            panel.setFrame(target, display: true)
            return
        }

        // SwiftUI springs the black shape (`Look.Motion`); the clear window only has to hold
        // it. Stepping the window's frame every 16 ms on its own curve re-laid out the whole
        // view each step and fought SwiftUI's spring: choppy. So the window jumps once to
        // fit both sizes plus the spring's overshoot, top edge fixed, and settles on the new
        // size after the motion ends. Clear pixels let clicks through meanwhile.
        let overshoot = 0.12
        let width = max(current.width, target.width) + abs(target.width - current.width) * overshoot
        let height = max(current.height, target.height) + abs(target.height - current.height) * overshoot
        let room = CGRect(x: target.midX - width / 2, y: target.maxY - height, width: width, height: height)
        if room != current { panel.setFrame(room, display: true) }
        frameTasks[displayID] = Task { @MainActor [weak self, weak panel] in
            try? await Task.sleep(for: .seconds(Self.motionSettles))
            guard !Task.isCancelled, let self else { return }
            frameTasks[displayID] = nil
            if model.state == .collapsed && model.nearNotch { makeRoom(true) } else { panel?.setFrame(target, display: true) }
        }
    }

    #if DEBUG
    /// Debug only: how smooth a notch motion was. Every frame's gap for 0.8 s after a state
    /// change; logs the count, the slowest and how many took over 20 ms ("Notch motion:").
    @MainActor final class NotchFrameProbe: NSObject {
        private static var current: NotchFrameProbe?
        private var link: CADisplayLink?
        private var last: CFTimeInterval?
        private var gaps: [CFTimeInterval] = []
        private var start: CFTimeInterval = 0
        private let label: String

        private init(label: String) { self.label = label }

        static func measure(_ view: NSView, label: String) {
            current?.finish()
            let probe = NotchFrameProbe(label: label)
            let link = view.displayLink(target: probe, selector: #selector(tick(_:)))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
            link.add(to: .main, forMode: .common)
            probe.link = link
            probe.start = CACurrentMediaTime()
            current = probe
        }

        @objc private func tick(_ link: CADisplayLink) {
            let now = link.timestamp
            if let last { gaps.append(now - last) }
            last = now
            if now - start > 0.8 { finish() }
        }

        private func finish() {
            link?.invalidate()
            link = nil
            guard !gaps.isEmpty else { return }
            let slow = gaps.filter { $0 > 0.02 }.count
            let at = gaps.indices.filter { gaps[$0] > 0.02 }.map { "#\($0):\(Int(gaps[$0] * 1000))" }.joined(separator: " ")
            let worst = Int((gaps.max() ?? 0) * 1000)
            Log.app.notice("Notch motion \(self.label, privacy: .public): \(self.gaps.count, privacy: .public) frames, \(slow, privacy: .public) over 20 ms, slowest \(worst, privacy: .public) ms (\(at, privacy: .public))")
            if Self.current === self { Self.current = nil }
        }
    }
    #endif

    /// Long enough for the open spring and the close curve to come to rest.
    private static let motionSettles = 0.8

    private static let collectionBehavior: NSWindow.CollectionBehavior =
        [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]

    private func makePanel(_ frame: CGRect, notch: Rect?, displayID: UInt32) -> Panel {
        let panel = Panel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        // Above the menu bar, where the notch is; below the dock and the companion (`WindowLayers`).
        panel.level = WindowLayers.notch
        panel.collectionBehavior = Self.collectionBehavior
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        // Never in screenshots, screen recordings or screen sharing (user's report, 2026-11-04:
        // "the notch is visible in a screenshot"); its glow too.
        panel.sharingType = .none
        let host = PullHostingView(rootView: NotchView(
            model: model, displayID: displayID, notch: notch, music: music, shelf: shelf,
            settings: settings, speech: speech, speaker: speaker, searxng: searxng,
            onDragIn: { [weak self] in self?.dragArrived() },
            onTabChange: { [weak self] tab in
                guard let self else { return }
                model.editing = false  // the field it was typing in is gone
                StudioModel.shared.cameraWaits = false
                model.tab = tab
                self.place()
            },
            onCollapse: { [weak self] in self?.apply(.escape) }))
        host.onScroll = { [weak self] in self?.scrolled($0) }
        host.autoresizingMask = [.width, .height]
        panel.contentView = host
        return panel
    }

    // MARK: Pointer and keys

    /// The pointer, read from every mouse move (a non-activating panel gets no hover events
    /// while another app is in front): staying on the notch for `openDwell` opens
    /// it (a click opens at once). Leaving folds it back after `leaveHold`.
    /// On and off use `NotchPanel.pointerOn`'s hysteresis.
    private func watchPointer() {
        let moved: (NSEvent) -> Void = { [weak self] _ in MainActor.assumeIsolated { self?.pointerMoved() } }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: moved) {
            pointerMonitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: { event in
            moved(event)
            return event
        }) { pointerMonitors.append(local) }
        if let click = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown, handler: { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, event.window is Panel else { return }
                guard self.model.state == .collapsed, self.onHandle else { return }
                self.apply(.clicked)
            }
            return event
        }) { pointerMonitors.append(click) }
        if let scroll = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.swiped(event) }
            return event
        }) { pointerMonitors.append(scroll) }
    }

    // MARK: The deck

    /// Sideways on the open notch, by trackpad or mouse wheel: the next card (`SwipeGesture`). Watched before the
    /// views get it, so it works over the chat and the script, which scroll up and down.
    private func swiped(_ event: NSEvent) {
        guard event.momentumPhase.isEmpty, let panel = event.window as? Panel else { return }
        var began = event.phase == .began
        if event.phase.isEmpty {  // a mouse
            began = event.timestamp - lastWheel > SwipeGesture.wheelRest
            lastWheel = event.timestamp
        }
        let unit = event.hasPreciseScrollingDeltas ? 1 : SwipeGesture.wheelLine
        let step = swipe.add(deltaX: Double(event.scrollingDeltaX) * unit, deltaY: Double(event.scrollingDeltaY) * unit, began: began,
                             ended: event.phase == .ended || event.phase == .cancelled)
        guard let step, model.state == .expanded, model.showsDeck, !CleaningMode.shared.on, !Self.scrollsSideways(under: event, in: panel) else { return }
        let deck = model.deck
        // The row stops at either end (user's ask, 2026-12-25).
        guard let card = NotchDeck.card(from: model.tab, by: step, in: deck) else { return }
        browse(to: card)
    }

    /// Whether what's under the pointer has more to scroll sideways (the shelf's files).
    private static func scrollsSideways(under event: NSEvent, in panel: Panel) -> Bool {
        var view = panel.contentView?.hitTest(event.locationInWindow)
        while let current = view {
            if let scroll = current as? NSScrollView, let content = scroll.documentView,
               content.frame.width > scroll.contentView.bounds.width + 1 { return true }
            view = current.superview
        }
        return false
    }

    private func browse(to card: Model.Tab) {
        let deck = model.deck
        guard card != model.tab, deck.contains(card) else { return }
        settings.notchDeckSeen = true
        model.editing = false
        StudioModel.shared.cameraWaits = true  // passing Studio doesn't turn the camera on
        slideTask?.cancel()
        model.sliding = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        #if DEBUG
        activePanel?.contentView.map { NotchFrameProbe.measure($0, label: "card → \(card), \(model.pictures[card] == nil ? "blank" : "pictured")") }
        #endif
        model.tab = card
        place()
        slideTask = Task { [weak self] in
            try? await Task.sleep(for: self?.model.pictures[card] == nil ? Self.slideTime : Self.restTime)
            guard !Task.isCancelled else { return }
            self?.model.sliding = false
            self?.pictureWhenStill()
        }
    }
    /// The card's spring (`DeckFan`) looks still by then.
    static let slideTime = Duration.milliseconds(300)
    /// It is still by then: a card with its picture up can wait for that, so building its page holds nothing up.
    static let restTime = Duration.milliseconds(450)

    /// The open card's front page, for when it slides in again (`Model.pictures`; in memory only). Drawing
    /// it holds everything up 90-155 ms (measured 2026-12-29), so once a visit, when nothing moves:
    /// the card and the pointer both still for a second.
    private func pictureWhenStill() {
        pictureTask?.cancel()
        let tab = model.tab
        pictureTask = Task { @MainActor [weak self] in
            var pointer = NSEvent.mouseLocation
            while true {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self, model.state == .expanded, model.tab == tab, model.onStage, model.job(tab) == nil else { return }
                let still = NSEvent.mouseLocation == pointer
                pointer = NSEvent.mouseLocation
                guard still, model.settled, !model.sliding, !model.goesBack, !model.showsKeys, !model.editing, CardMenuList.close == nil,
                      let view = activePanel?.contentView else { continue }
                let start = ContinuousClock.now
                model.pictures[tab] = Self.picture(in: view, notch: activeNotch)
                Log.app.notice("Card pictured in \(String(describing: ContinuousClock.now - start), privacy: .public)")
                return
            }
        }
    }
    private var pictureTask: Task<Void, Never>?

    /// What's under the open card's strip, as drawn in `view`.
    static func picture(in view: NSView, notch: Rect?) -> NSImage? {
        let page = CGRect(x: view.bounds.midX - DeckLayout.card.width / 2, y: DeckLayout.cardTop(DeckLayout.top(notch)) + DeckLayout.strip,
                          width: DeckLayout.card.width, height: DeckLayout.card.height - DeckLayout.strip)
        guard let rep = view.bitmapImageRepForCachingDisplay(in: page) else { return nil }
        view.cacheDisplay(in: page, to: rep)
        let image = NSImage(size: page.size)
        image.addRepresentation(rep)
        return image
    }
    private var activeNotch: Rect? {
        NSScreen.screens.first { Self.displayID($0) == model.activeDisplay }.flatMap(Self.notch) ?? (model.activeDisplay == nil ? model.notch : nil)
    }

    /// The dock's jobs changed: their cards follow. One that's gone while shown leaves you on Home.
    func jobsChanged(_ entries: [BackgroundJobs.Entry]) {
        model.jobs = entries
        guard case .job(let id) = model.tab, !entries.contains(where: { $0.id == id }) else { return }
        model.tab = .home
        place()
    }

    private func pointerMoved() {
        guard model.state != .hidden else { return }
        let mouse = NSEvent.mouseLocation, point = Point(x: mouse.x, y: mouse.y)
        // Folded: any display's handle can be opened. Open: only its own display counts,
        // so the other monitor's handle neither keeps it open nor opens a second one.
        let active = model.state == .collapsed ? nil : model.activeDisplay
        let inside = panels.contains { displayID, panel in
            (active == nil || displayID == active) && panel.isVisible
                && NotchPanel.pointerOn(point, frame: Self.rect(targets[displayID] ?? panel.frame), wasOn: pointerInside && model.state == .expanded)
        }
        // Near the notch (80 pt around it, at the top): the window gets ready to open.
        var nearest = panels.first { displayID, panel in
            panel.isVisible && (targets[displayID] ?? panel.frame).insetBy(dx: -80, dy: -60).contains(mouse)
        }?.key
        if nearest != nil, !model.nearNotch, Self.inMissionControl { nearest = nil }
        let near = nearest != nil
        if model.nearNotch != near || near && model.nearDisplay != nearest {
            model.nearDisplay = nearest
            model.nearNotch = near
            makeRoom(near)
        }
        guard inside != pointerInside else { return }
        pointerInside = inside
        pointerChanged()
    }

    /// The pointer is on a folded handle itself, and Mission Control isn't up: only then does it open.
    private var onHandle: Bool { handleUnderPointer != nil }

    /// The display whose folded handle that is.
    private var handleUnderPointer: UInt32? {
        let mouse = NSEvent.mouseLocation
        guard let display = targets.first(where: { NotchPanel.pointerOn(Point(x: mouse.x, y: mouse.y), frame: Self.rect($0.value), wasOn: false) })?.key,
              !Self.inMissionControl else { return nil }
        return display
    }

    /// Shows the handle and starts the companion's circle, or takes both away.
    private func hold(_ display: UInt32?) {
        guard model.holding != display else { return }
        model.holding = display
        model.onHold(display != nil)
    }

    /// Mission Control puts a window over each screen, above the menu bar's level less one or two:
    /// WindowManager's at 19 (macOS 27), the Dock's at 18 before (measured 2026-12-25).
    private static var inMissionControl: Bool {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return windows.contains {
            ["Dock", "WindowManager"].contains($0[kCGWindowOwnerName as String] as? String) && [18, 19].contains($0[kCGWindowLayer as String] as? Int)
        }
    }

    private func pointerChanged() {
        holdTask?.cancel()
        hold(nil)
        if pointerInside {
            guard model.state == .collapsed, let display = handleUnderPointer else { return }
            hold(display)
            holdTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(NotchPanel.openDwell))
                guard !Task.isCancelled, let self else { return }
                hold(nil)
                guard model.state == .collapsed, onHandle else { return }
                // A light tick on the trackpad as it opens (adapted from Sentient OS, AGPL-3.0).
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                apply(.pointerStayed)
            }
            return
        }
        guard model.state == .expanded, !model.holdsOpen, model.morning == nil else { return }
        holdTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(NotchPanel.leaveHold))
            guard !Task.isCancelled else { return }
            self?.apply(.pointerLeft)
        }
    }

    /// Two fingers on the trackpad over the notch: down opens, up closes (`PullGesture`).
    private func scrolled(_ event: NSEvent) {
        // Prompting in the notch: two fingers scroll the script, not pull the notch.
        if StudioModel.shared.inNotch {
            StudioModel.shared.scroll(by: -(event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 8))
            return
        }
        guard event.hasPreciseScrollingDeltas else { return }  // a mouse wheel isn't a pull
        let ended = event.phase == .ended || event.phase == .cancelled || event.momentumPhase == .began
        // A sideways swipe's drift up or down isn't a pull.
        if let pulled = pull.add(deltaY: swipe.isSideways ? 0 : Double(event.scrollingDeltaY), inverted: event.isDirectionInvertedFromDevice, ended: ended),
           model.state == .expanded || onHandle {
            apply(pulled)
        }
    }

    /// Something is being dragged, wherever it is: onto the handle, and Inventory opens at once to take it (user's ask,
    /// 2026-12-31). The folded notch itself gets no drags, and not every app tells of the pointer's moves during one.
    func dragMoved(to mouse: CGPoint = NSEvent.mouseLocation) {
        if model.state == .expanded {
            let over = model.tab == .shelf && targets.contains { isActive($0.key) && $0.value.insetBy(dx: 0, dy: -2).contains(mouse) }
            if dragFromHere == nil { dragFromHere = over }  // one of the Shelf's own, on its way out
            shelfIt(over && dragFromHere == false)
        } else if dragFromHere == nil { dragFromHere = false }
        guard model.state == .collapsed else { return pointerMoved() }
        guard targets.contains(where: { NotchPanel.takesDrag(Point(x: mouse.x, y: mouse.y), handle: Self.rect($0.value)) }) else { return }
        hold(nil)
        dragArrived()
        shelfIt(model.state == .expanded)
    }

    /// Let go of, wherever that was.
    func dragEnded() {
        shelfIt(false)
        dragFromHere = nil
    }

    private var dragFromHere: Bool?
    private var saysShelfIt = false
    /// The companion's pill while something's held over the top of the screen (user's ask, 2027-01-02).
    private func shelfIt(_ over: Bool) {
        guard over != saysShelfIt else { return }
        saysShelfIt = over
        TakeMeThere.say?(over ? "shelf it!" : nil)
    }

    /// A file dragged onto the closed notch: open on the shelf, ready to drop.
    private func dragArrived() {
        guard model.state == .expanded || !Self.inMissionControl else { return }
        model.tab = .shelf
        model.tool = .main
        if model.state != .expanded { apply(.clicked) } else { place() }
    }

    /// Lookup's chat about files dropped on the ring. A chat stays open with the pointer elsewhere; the
    /// empty card folded under the user, whose pointer was still at the ring (their report, 2026-12-26).
    /// It opens on Lookup's card, which turns into the chat once the window has its final size: put in
    /// before that, on the first opening after a start, the chat's field and back arrow were never
    /// drawn (their report, 2026-12-26).
    /// Already open on another card, Lookup slides in first as when it's picked by hand, and the chat waits
    /// until it's still: made on a card still arriving, its field, back arrow and answer were never drawn
    /// either (their report, 2026-12-27; `slideTime` was too soon). Already on its chat, nothing moves.
    func showLookup() {
        var arriving = false
        if model.state != .expanded {
            model.tab = .ask
            model.tool = nil
            apply(.clicked)
        } else if model.tab != .ask {
            model.tool = nil
            browse(to: .ask)
            arriving = true
        }
        Task { @MainActor in
            if arriving { try? await Task.sleep(for: .seconds(Self.motionSettles)) }
            await model.activeDisplay.flatMap { frameTasks[$0] }?.value
            guard model.state == .expanded, model.tab == .ask, model.showsChat else { return }
            model.tool = .main
        }
    }

    /// Back from drawing a box on the screen: open on Monitor's Watch.
    func showWatch() {
        model.tab = .monitor
        model.tool = .watch
        if model.state != .expanded { apply(.clicked) } else { place() }
    }

    /// A job picked in the menu bar's list: its card.
    func showJob(_ id: UUID) {
        guard model.jobs.contains(where: { $0.id == id }) else { return }
        if model.state != .expanded { apply(.clicked) }
        model.tab = .job(id)
        place()
    }

    /// Esc pressed in any app (from `InputInterceptor`, which already sees every key): closes
    /// the open panel, with no global key monitor of its own (adapted from Sentient OS, AGPL-3.0).
    func escapePressed() {
        if model.state == .expanded, !CardMenuList.tookEscape() { stepBack() }
    }

    /// Esc goes back a step, as the card's back arrow does, and closes from its front page (user's ask,
    /// 2026-12-29). One press can come twice (the key tap, then the panel's own monitor): once is enough.
    private var steppedBack = ContinuousClock.now - .seconds(1)
    func stepBack() {
        guard ContinuousClock.now - steppedBack > .milliseconds(200) else { return }
        steppedBack = .now
        if CleaningMode.shared.on || StudioModel.shared.inNotch || model.alarm { return apply(.escape) }
        if model.showsKeys {
            model.showsKeys = false
        } else if model.tab == .settings {
            model.editing = false
            model.tab = .home
            place()
        } else if model.goesBack {
            model.goBack()
        } else {
            apply(.escape)
        }
    }

    /// Typing with the cursor nowhere (a bubble or a button was clicked): it goes into Lookup's field, no click needed.
    func typeOn(_ typed: String) -> Bool {
        guard model.onStage, model.tab == .ask, !model.editing, !typed.isEmpty,
              // Not Return, Esc, ⌫, the arrows or F-keys; nor a space that would start a message (it presses buttons).
              typed.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) && !(0xF700...0xF8FF).contains($0.value) }),
              typed != " " || !model.chat.draft.isEmpty else { return false }
        model.chat.draft += typed
        model.chat.focusRequest += 1
        return true
    }

    #if DEBUG
    /// The screens whose notch can take the keyboard.
    var keyboardDisplays: [UInt32] { panels.filter(\.value.canBecomeKey).map(\.key) }
    #endif

    /// Left and right go to the next card, unless they move a cursor. In Toolbox the
    /// arrows go between its tiles or notes, and Return uses one.
    private func deckKey(_ event: NSEvent) -> Bool {
        // Units' keys: ⌘1 to ⌘8, or just the number when nothing's being typed.
        if model.onStage, model.tab == .toolbox, model.openTool == .units, event.window is Panel,
           let number = event.charactersIgnoringModifiers.flatMap(Int.init), UnitKind.allCases.indices.contains(number - 1) {
            let held = event.modifierFlags.intersection([.command, .option, .control])
            if held == .command || held.isEmpty && !(event.window?.firstResponder is NSText) {
                UnitsModel.shared.choose(UnitKind.allCases[number - 1])
                return true
            }
        }
        // The calculator's: its digits, signs and functions as typed, Return for =, ⌘C for what's on its screen.
        if model.onStage, model.tab == .toolbox, model.openTool == .calculator, event.window is Panel, !(event.window?.firstResponder is NSText) {
            let held = event.modifierFlags.intersection([.command, .option, .control]), calculator = CalculatorModel.shared
            if held == .command, event.charactersIgnoringModifiers == "c" { calculator.copy(); return true }
            let key: CalcKey? = switch event.keyCode {
            case 36, 76: .equals
            case 51: .delete
            default: event.characters?.first.flatMap(CalcKey.init(typed:))
            }
            if held.isEmpty, let key {
                if !event.isARepeat || key == .delete { calculator.press(key) }
                return true
            }
        }
        if event.window is Panel, (event.window?.firstResponder as? NSText)?.isEditable != true,
           event.modifierFlags.isDisjoint(with: [.command, .control]), typeOn(event.characters ?? "") { return true }
        guard event.window is Panel, model.onStage, !model.editing, !(event.window?.firstResponder is NSText),
              event.modifierFlags.isDisjoint(with: [.command, .option, .control]) else { return false }
        if model.fan != nil || model.showsGallery {
            switch event.keyCode {
            case 123...126:
                let step = [123: (-1, 0), 124: (1, 0), 125: (0, 1), 126: (0, -1)][event.keyCode] ?? (0, 0)
                if model.toolKey(x: step.0, y: step.1) { return true }
            case 36, 76:
                guard let spot = model.picked else { return false }
                model.use(spot)
                return true
            default: return false
            }
        }
        switch event.keyCode {
        case 36, 76 where model.tab == .ask: model.chat.focusRequest += 1
        case 123, 124 where model.tool == .week: HomeWeek.shared.turn(event.keyCode == 124 ? 1 : -1)
        case 125, 126 where model.tab == .home && model.tool == nil: HomeDay.shared.step(event.keyCode == 125 ? 1 : -1)
        case 123, 124:
            if let card = NotchDeck.card(from: model.tab, by: event.keyCode == 124 ? 1 : -1, in: model.deck) { browse(to: card) }
        default: return false
        }
        return true
    }

    /// Esc while the panel itself has the keyboard: taken here so the field doesn't beep.
    private func watchEscape(_ on: Bool) {
        escapeMonitors.forEach(NSEvent.removeMonitor)
        escapeMonitors.removeAll()
        guard on else { return }
        let escape: (NSEvent) -> Bool = { $0.keyCode == 53 }
        if let local = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            // A file picker sheet on the notch: Esc cancels it, not the notch under it.
            if MainActor.assumeIsolated({ self?.deckKey(event) ?? false }) { return nil }
            guard escape(event), event.window?.attachedSheet == nil, !(event.window is NSOpenPanel) else { return event }
            // Esc in the prompting notch stops the prompter (and the notch goes back to Studio).
            if StudioModel.shared.inNotch {
                MainActor.assumeIsolated { StudioModel.shared.stopPrompting() }
                return nil
            }
            MainActor.assumeIsolated { if !CardMenuList.tookEscape() { self?.stepBack() } }
            return nil
        }) { escapeMonitors.append(local) }
    }

    // MARK: Volume HUD

    /// A volume key (from `InputInterceptor`): set the volume ourselves and show the HUD in the
    /// notch's wings. False — the key goes to macOS untouched — when the HUD is off, the panel is
    /// hidden or open, there's no notch, or the device won't take it.
    func handleVolumeKey(_ key: VolumeStep.Key, fine: Bool) -> Bool {
        guard settings.notchVolumeHUD, model.state == .collapsed, let screen = Self.screen,
              Self.notch(on: screen) != nil, let now = SystemVolume.read() else { return false }
        let next = VolumeStep.apply(key, volume: now.volume, muted: now.muted, fine: fine)
        guard SystemVolume.write(volume: next.volume, muted: next.muted) else { return false }
        showHUD((next.muted ? 0 : next.volume, next.muted, false))
        return true
    }

    /// A brightness key: the built-in screen's brightness set here, the sky's time of day shown
    /// in the wings. False (the key goes to macOS) in the same cases as the volume's, or when
    /// the brightness can't be read or set (`SystemBrightness`).
    func handleBrightnessKey(_ key: VolumeStep.Key, fine: Bool) -> Bool {
        guard settings.notchBrightnessHUD, model.state == .collapsed, let screen = Self.screen,
              Self.notch(on: screen) != nil, let now = SystemBrightness.read() else { return false }
        let next = BrightnessStep.apply(key, level: now, fine: fine)
        guard SystemBrightness.write(next) else { return false }
        showHUD((next, false, true))
        return true
    }

    private func showHUD(_ hud: (level: Double, muted: Bool, sky: Bool)) {
        if model.hud == nil { model.activeDisplay = Self.displayUnderPointer() }
        let first = model.hud == nil || model.hud?.sky != hud.sky
        model.hud = hud
        if first { place() }
        hudTask?.cancel()
        hudTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled, let self else { return }
            model.hud = nil
            place()
        }
    }

    #if DEBUG
    /// `CLICKBAIT_TEST_NOTCH`: opens the panel, then reports its state and layer.
    func debugOpen() -> String {
        apply(.clicked)
        return "state \(model.state), level \(primaryPanel?.level.rawValue ?? -1) (dock \(WindowLayers.dock.rawValue)), displays \(panels.count)"
    }

    func debugClose() { apply(.escape) }

    /// For the test driver: the notch panel's frame (AppKit points), if it's showing.
    var debugPanelFrame: CGRect? { primaryPanel.map { $0.frame } }

    /// For the test driver: every display's notch panel frame.
    var debugPanelFrames: [CGRect] { panels.values.map(\.frame) }

    var debugFrame: String { "\(primaryPanel?.frame ?? .zero), visible \(primaryPanel?.isVisible ?? false), displays \(panels.count)" }

    /// The pointer coming staying on the notch opens it; leaving starts the fold.
    func debugHover() async -> String {
        let before = primaryPanel?.frame.width ?? 0
        pointerInside = true
        pointerChanged()
        try? await Task.sleep(for: .seconds(0.6))
        let opened = model.state == .expanded
        pointerInside = false
        pointerChanged()
        try? await Task.sleep(for: .seconds(0.6))
        return "width \(before) → open \(opened), then folded \(model.state == .collapsed), displays \(panels.count)"
    }

    /// Renders the open panel and the closed music wings to `folder` (the screen can't be
    /// captured here).
    /// The panel as it draws in `state` on `tab`, hosted in an offscreen window (never shown) so
    /// AppKit-backed views — the shelf's note, the file drag handle — draw too, unlike
    /// `ImageRenderer`. For the UI smoke tests (ClickBaitTests) and `debugRender`.
    func snapshot(_ state: NotchPanel.State, tab: Model.Tab = .home,
                  activity: Bool = false, chat: ChatModel? = nil, keys: Bool = false,
                  tool: Model.Tool? = nil,
                  hud: (level: Double, muted: Bool)? = nil, sky: Double? = nil) -> NSBitmapImageRep? {
        let hud = sky.map { (level: $0, muted: false, sky: true) } ?? hud.map { (level: $0.level, muted: $0.muted, sky: false) }
        let saved = (model.state, model.tab, model.activity, model.chat, model.onResize, model.showsKeys, model.hud)
        let savedTool = model.tool
        defer { model.tool = savedTool; model.still = false }
        model.still = true
        defer { (model.state, model.tab, model.activity, model.chat, model.onResize, model.showsKeys, model.hud) = saved }
        model.onResize = {}  // a render: the real window stays as it is
        (model.state, model.tab, model.activity, model.showsKeys, model.hud) = (state, tab, activity, keys, hud)
        if let chat { model.chat = chat }
        model.tool = tool
        let look = NotchPanel.shape(state, notch: model.notch, activity: activity, hud: hud != nil,
                                    shelf: tab == .shelf, settings: tab == .settings, mirror: tab == .mirror, chat: model.showsChat, prompter: model.pageSize)
        let size = NSSize(width: look.width + 2 * NotchPanel.ear + 60, height: look.height + 30)
        let host = NSHostingView(rootView: NotchView(
            model: model, notch: model.notch, music: music, shelf: shelf,
            settings: settings, speech: speech, speaker: speaker, searxng: searxng,
            onDragIn: {}, onTabChange: { _ in }, onCollapse: {})
            .frame(width: size.width, height: size.height)
            .background(Color(red: 0.12, green: 0.16, blue: 0.22)))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless,
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: Paper.notes)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        return host.sharpRep()
    }

    /// The open notch in a window off every screen, `moment` seconds after something changes: one
    /// picture of a motion. (One a run: taking a picture holds the motion up.)
    func film(tab: Model.Tab, tool: Model.Tool? = nil, from state: NotchPanel.State = .expanded, at moment: Double, _ change: () -> Void) async -> NSBitmapImageRep? {
        model.onResize = {}
        (model.state, model.tab, model.folding) = (state, tab, false)
        (model.tool, model.picked) = (tool, nil)
        let size = NSSize(width: DeckLayout.size.width + 60, height: DeckLayout.size.height + 30)
        let host = NSHostingView(rootView: NotchView(
            model: model, notch: model.notch, music: music, shelf: shelf,
            settings: settings, speech: speech, speaker: speaker, searxng: searxng,
            onDragIn: {}, onTabChange: { _ in }, onCollapse: {})
            .frame(width: size.width, height: size.height)
            .background(Color(red: 0.12, green: 0.16, blue: 0.22)))
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -20000, y: -20000), size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.ignoresMouseEvents = true  // the real pointer lifts no card in the picture
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        try? await Task.sleep(for: .seconds(1.1))
        if state == .expanded, tool == nil {
            let start = ContinuousClock.now
            model.pictures[tab] = Self.picture(in: host, notch: model.notch)
            print("PICTURE \(tab) \(ContinuousClock.now - start)")
        }
        change()
        try? await Task.sleep(for: .seconds(moment))
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return nil }
        host.cacheDisplay(in: host.bounds, to: rep)
        return rep
    }

    func debugRender(to folder: String) {
        let cover = NSImage(size: NSSize(width: 200, height: 200), flipped: false) { rect in
            NSGradient(colors: [NSColor(red: 0.15, green: 0.3, blue: 0.85, alpha: 1), NSColor(red: 0.85, green: 0.7, blue: 0.4, alpha: 1)])?
                .draw(in: rect, angle: -40)
            return true
        }
        music.debugFake(title: "Green Light", artist: "Lorde", duration: 234, position: 177, artwork: cover)
        for (name, state, activity) in [("notch-open", NotchPanel.State.expanded, true), ("notch-wings", .collapsed, true),
                                        ("notch-empty", .expanded, false)] {
            let saved = (model.state, model.activity)
            model.state = state
            model.activity = activity
            if !activity { music.debugClear() }
            let look = NotchPanel.shape(state, notch: model.notch, activity: activity, hud: false)
            let view = NotchView(model: model, notch: model.notch, music: music, shelf: shelf,
                settings: settings, speech: speech, speaker: speaker,
                searxng: searxng,
                onDragIn: {}, onTabChange: { _ in }, onCollapse: {})
                .frame(width: look.width + 2 * NotchPanel.ear + 60, height: look.height + 30)
                .background(Color(red: 0.12, green: 0.16, blue: 0.22))
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            if let image = renderer.nsImage, let tiff = image.tiffRepresentation,
               let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: folder).appending(path: "\(name).png"))
            }
            (model.state, model.activity) = saved
        }
        // Every mood, large, then at header size.
        let sheet = VStack(alignment: .leading, spacing: 20) {
            ForEach([64.0, 26], id: \.self) { size in
                HStack(spacing: 24) { ForEach(MarkMood.allCases, id: \.self) { Mark(mood: $0, size: size, badge: true) } }
            }
        }
        .padding(24)
        .background(Color.black)
        let renderer = ImageRenderer(content: sheet)
        renderer.scale = 2
        if let image = renderer.nsImage, let tiff = image.tiffRepresentation,
           let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: folder).appending(path: "notch-mark.png"))
        }
    }

    /// `CLICKBAIT_TEST_NOTCH_HUD`: one volume-up through the HUD, then the volume put back exactly.
    func debugHUD() -> String {
        guard let before = SystemVolume.read() else { return "no output device volume" }
        let taken = handleVolumeKey(.up, fine: false)
        let after = SystemVolume.read()
        _ = SystemVolume.write(volume: before.volume, muted: before.muted)
        return "taken \(taken), volume \(before.volume) → \(after?.volume ?? -1), restored \(SystemVolume.read().map { abs($0.volume - before.volume) < 0.001 } ?? false)"
    }
    #endif
}

extension NSView {
    /// The view drawn at `scale` × its points: offscreen windows draw at 1× otherwise, which
    /// looks soft once the picture is shown anywhere bigger than its points (renders, the site).
    func sharpRep(scale: CGFloat = 3) -> NSBitmapImageRep? {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(bounds.width * scale),
                                         pixelsHigh: Int(bounds.height * scale), bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        rep.size = bounds.size
        cacheDisplay(in: bounds, to: rep)
        return rep
    }
}
