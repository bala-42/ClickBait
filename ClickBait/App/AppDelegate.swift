import ClickBaitCore
import ScriptingBridge
import AppKit
import ScreenCaptureKit
import SwiftUI

@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    // NSApplication.delegate is weak, so the delegate is kept alive here.
    private static var shared: AppDelegate?

    private let settings = AppSettings()
    private let permissions = PermissionsManager()
    private lazy var speech = SpeechModelManager(settings: settings)
    private lazy var coordinator = AskCoordinator(settings: settings, speech: speech)
    private lazy var hotkey = HotkeyMonitor { [weak self] event in
        switch event {
        case .dictatePressed, .dictateReleased, .dictateCancelled: self?.dictation.handle(event)
        case .launchPressed, .launchReleased, .launchCancelled: self?.launcher.handle(event)
        default: self?.coordinator.handle(event)
        }
    }
    private lazy var dictation = DictationController(coordinator: coordinator, overlay: overlay)
    private var statusBar: StatusBarController?
    private let overlay = OverlayController()
    private lazy var greeter = Greeter(settings: settings, overlay: overlay)
    private lazy var capsules = CapsuleController()
    private lazy var notch = NotchController(settings: settings, speech: speech, speaker: coordinator.speaker)
    /// "Remember with ClickBait" in the Services menu.
    private let servicesProvider = ServicesProvider()
    /// Blue highlights and arrows on screen (`GuidanceController`).
    private lazy var guidance = GuidanceController()
    /// Done jobs whose result pill has been shown (or is waiting to be).
    private var announcedJobs: Set<UUID> = []
    /// The last done pill, so the next one says something else.
    private var lastDoneLine: String?
    private var askingSuggestions: Set<UUID> = []
    private let backgroundJobs = BackgroundJobs()
    private let chat = ChatController()
    /// The notch's own Ask conversation, separate from the overlay chat.
    private let notchChat = NotchChat()
    private let stepTracker = StepTracker()
    private let agents = AgentWatcher()
    private let health = HealthWatcher()
    private let nextUp = NextUpWatcher()
    /// Shelf archives already offered a peek: never asked twice.
    private var offeredPeeks: Set<URL> = []
    private let confirm = ConfirmController()
    private let escape = InputInterceptor()
    private lazy var launcher = LauncherController(overlay: overlay)
    /// Shake while dragging: the companion opens into the file options.
    private lazy var dropRing: DropRingController = DropRingController(shelf: notch.shelf, overlay: overlay, confirm: confirm,
                                                   ask: { [weak self] files in
                                                       guard let self else { return }
                                                       notchChat.ask(about: files, from: dropRing.page(excluding: settings.blocklist))
                                                       notch.showLookup()
                                                   })
    /// The "let's see! / later." pill is up.
    private var readyPillShown = false
    /// Where the companion was at the last hotkey press: the chat's place.
    private var invokedPoint: CGPoint?
    private lazy var tutorial = TutorialController(overlay: overlay)
    private lazy var morning = MorningBrief(settings: settings)
    private lazy var onboardingWindow = OnboardingWindowController(permissions: permissions, settings: settings, speech: speech)

    static func main() {
        LidSleep.holdIfAsked()
        let app = NSApplication.shared
        let delegate = AppDelegate()
        shared = delegate
        app.delegate = delegate
        // A regular app (user's ask, 2026-10-25): in the Dock while it runs, ⌘-Tab, its own
        // menus when in front. It was a menu-bar-only accessory.
        app.setActivationPolicy(.regular)
        app.run()
    }

    /// Clicking ClickBait in the Dock: its window (setup, or "you're set" with the shortcuts).
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        onboardingWindow.show()
        return false
    }

    // The app menu's actions (the application passes them to its delegate).
    @objc func showAbout() { statusBar?.openAbout() }
    @objc func showSetup() { onboardingWindow.show() }

    /// The menus a regular app has when in front: ClickBait's, Edit (so ⌘C, ⌘V and ⌘A work in
    /// its text fields) and Window.
    private static func mainMenu() -> NSMenu {
        let main = NSMenu()
        func menu(_ title: String, _ items: [NSMenuItem]) {
            let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let submenu = NSMenu(title: title)
            items.forEach(submenu.addItem)
            holder.submenu = submenu
            main.addItem(holder)
        }
        func item(_ title: String, _ action: Selector, _ key: String, _ modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = modifiers
            return item
        }
        menu("Deckhand", [
            item("About Deckhand", #selector(AppDelegate.showAbout), ""),
            item("Setup and Permissions…", #selector(AppDelegate.showSetup), ","),
            .separator(),
            item("Hide Deckhand", #selector(NSApplication.hide(_:)), "h"),
            item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
            item("Show All", #selector(NSApplication.unhideAllApplications(_:)), ""),
            .separator(),
            item("Quit Deckhand", #selector(NSApplication.terminate(_:)), "q"),
        ])
        menu("Edit", [
            item("Undo", Selector(("undo:")), "z"),
            item("Redo", Selector(("redo:")), "z", [.command, .shift]),
            .separator(),
            item("Cut", #selector(NSText.cut(_:)), "x"),
            item("Copy", #selector(NSText.copy(_:)), "c"),
            item("Paste", #selector(NSText.paste(_:)), "v"),
            item("Select All", #selector(NSText.selectAll(_:)), "a"),
        ])
        menu("Window", [
            item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
            item("Close", #selector(NSWindow.performClose(_:)), "w"),
        ])
        return main
    }

    /// Hosting the UI smoke tests (ClickBaitTests): nothing starts, and a running ClickBait is
    /// left alone (no other instance is quit, no model unloaded).
    static let isHostingTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    /// Lets Ollama free the models it kept loaded for ClickBait.
    func applicationWillTerminate(_ notification: Notification) {
        AppVolumeMixer.shared.stopAll()  // every app's own sound back, untapped
        KeepAwake.shared.pause()
        ScreenSwitches.shared.stop()
        guard !Self.isHostingTests else { return }
        backgroundJobs.removeAll()
        capsules.removeAll()
        settings.makeProvider().unload()
    }

    /// Smart search's index: a first pass a minute after launch, then every 30 minutes, at
    /// low priority. Fetches the search model too if this Mac's brain came before it.
    private func startSearchIndex() {
        let settings = settings
        Task.detached(priority: .background) {
            try? await Task.sleep(for: .seconds(60))
            if let installed = await OllamaSetup.installedModels(),
               !installed.contains(where: { $0.hasPrefix(Embedder.model) }) {
                try? await OllamaSetup.pull(Embedder.model) { _ in }
            }
            while !Task.isCancelled {
                let options = await MainActor.run { settings.visionOptions }
                await SearchIndex.shared.refresh(options)
                try? await Task.sleep(for: .seconds(30 * 60))
            }
        }
        Self.watchPictures(settings)
    }

    /// Folder changes update Vision Memory within seconds (`PictureWatcher`).
    static func watchPictures(_ settings: AppSettings) {
        PictureWatcher.shared.watch(settings.visionFolders) {
            let options = settings.visionOptions
            Task.detached(priority: .background) { await SearchIndex.shared.refresh(options, quick: true) }
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.appearance = NSAppearance(named: .darkAqua)  // dark sheets, whatever the Mac's look; the notes stay light
        guard !Self.isHostingTests else { return }
        NSApp.mainMenu = Self.mainMenu()
        dictation.noteTarget = { [weak self] in
            guard let note = self?.notch.model.note, note.isTyping else { return PadController.shared.typing ?? PostItNotes.shared.typing }
            return note.textView
        }
        NSApp.servicesProvider = servicesProvider
        NSUpdateDynamicServices()
        #if DEBUG
        if SelfTest.runBeforeLaunch(settings: settings) { return }  // every switch: SelfTest
        #endif
        terminateOtherInstances()
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        Log.app.notice("ClickBait \(version, privacy: .public) launched")
        #if DEBUG
        StallTrap.shared.start()
        #endif

        let statusBar = StatusBarController(
            settings: settings,
            onOpenPermissions: { [weak self] in self?.onboardingWindow.show() },
            onDebugCapsuleTest: { [weak self] in
                #if DEBUG
                self?.coordinator.runDebugCapsuleTest()
                #endif
            },
            onShowCapsule: { [weak self] in self?.notch.showJob($0) }
        )
        self.statusBar = statusBar
        statusBar.onToggleNotch = { [weak self] in self?.notch.setEnabled($0) }
        notch.model.menuBar = statusBar
        // Nil is success: never `?? reason` (it turned every start into "isn't ready" while the
        // microphone recorded on, with no stop button: 2026-10-24, as the dock's once did).
        let voice = ChatModel.Voice(
            start: { [weak self] in
                guard let self else { return "Deckhand isn't ready." }
                return coordinator.startCardRecording()
            },
            finish: { [weak self] in
                guard let self else { return .failure(AskCoordinator.CardVoiceError(message: "Deckhand isn't ready.")) }
                return await coordinator.finishCardRecording()
            },
            cancel: { [weak self] in self?.coordinator.cancelCardRecording() },
            level: { [weak self] in self?.coordinator.cardMicrophoneLevel ?? 0 })
        notchChat.model.voice = voice
        chat.model.voice = voice
        coordinator.onCardRecordingDropped = { [weak self] in
            self?.notchChat.model.voiceDrops += 1
            self?.chat.model.voiceDrops += 1
        }
        notch.model.permissions = permissions
        escape.onVolumeKey = { [weak self] key, fine in self?.notch.handleVolumeKey(key, fine: fine) ?? false }
        escape.onBrightnessKey = { [weak self] key, fine in self?.notch.handleBrightnessKey(key, fine: fine) ?? false }
        overlay.start()
        greeter.start(helloAtLaunch: true)  // by the cursor too, not only the notch's (user's ask, 2026-10-23)
        // Morning cards: a done "Good morning" card in the dock, its cards as the suggestions.
        morning.present = { [weak self] text in self?.notch.showMorning(text) ?? false }
        morning.start()
        startSearchIndex()
        #if DEBUG
        if ProcessInfo.processInfo.environment["CLICKBAIT_TEST_GREETING"] != nil {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(2))
                self?.overlay.showGreeting(Greeting.line(at: Date(), recent: []).text)
            }
        }
        #endif
        notch.model.mood = { [overlay] in overlay.model.markMood }
        notch.model.onHold = { [overlay] in overlay.setHolding($0) }
        overlay.onGuide = { [weak self] in self?.notch.makeRoom() }
        // The worst thing wrong right now (`HealthLadder`), read each time the menu or the notch opens.
        // A permission counts as off only once refused: Microphone not asked yet is asked on first use.
        let checkHealth: @MainActor () async -> HealthLadder.Item? = { [settings, permissions] in
            await permissions.refreshInBackground()
            let off = [PermissionKind.screenRecording, .accessibility, .microphone]
                .filter { permissions.status(of: $0) == .denied }.map(\.title)
            return HealthLadder.worst(model: await settings.makeProvider().health(), permissionsOff: off)
        }
        notch.model.checkHealth = checkHealth
        SoundCues.on = { [settings] in settings.soundCues && !settings.muted && !ScreenSwitches.shared.presenting }
        statusBar.checkHealth = checkHealth
        // The notch's Ask is its own conversation, kept like the shelf (`NotchChat`); the
        // overlay chats (⌃⌥, ⌥⌘) are separate and never touch it.
        notchChat.brain = { [weak self] in self?.settings.ollamaModel ?? "" }
        SkillStore.shared.brain = { [weak self] in self?.settings.ollamaModel ?? "" }
        notchChat.pictureBrain = { [weak self] in
            guard let self, let installed = await OllamaSetup.installedModels() else { return nil }
            return Brain.forPictures(chosen: settings.ollamaModel, installed: installed)
        }
        notchChat.look = { [weak self] in
            guard let self, CGPreflightScreenCaptureAccess(),
                  let capture = try? await coordinator.capturer.captureDisplayUnderCursor(
                      excluding: settings.blocklist, ignoreClickBait: settings.ignoreNotchInCaptures) else { return nil }
            return try? await ScreenshotEncoder.encodeInBackground(capture.image).jpeg
        }
        notchChat.page = { [settings] in
            let blocked = settings.blocklist
            return await Task.detached(priority: .userInitiated) { AXInspector.frontOrigin().flatMap { AXInspector.page(of: $0, excluding: blocked) } }.value
        }
        notchChat.read = { [weak self] in self?.coordinator.readAloud($0) ?? "" }
        notchChat.stopReading = { [weak self] in
            guard let speaker = self?.coordinator.speaker, speaker.isSpeaking else { return false }
            speaker.stop()
            return true
        }
        notchChat.highlighted = { [settings] in
            guard let front = NSWorkspace.shared.frontmostApplication, !settings.blocklist.isBlocked(bundleID: front.bundleIdentifier) else { return nil }
            let pid = front.processIdentifier
            return await Task.detached(priority: .userInitiated) { AXInspector.snapshot(frontmostPID: pid).selectedText }.value
        }
        notchChat.searchSettings = { [weak self] in
            guard let self else { return nil }
            let options = settings.visionOptions
            let why = !settings.visionDescribe ? "Describe multimedia is off"
                : !options.onBattery && VisionOptions.onBatteryPower ? "I read them while the Mac is plugged in" : nil
            return (PadController.shared.words, options, why)
        }
        notchChat.talkBack = { [settings] text, history in
            await CrewTalk.shared.reply(to: text, from: settings.crew, user: settings.callsYou, remembers: settings.crewRemembers, history: history, provider: settings.makeProvider())
        }
        notchChat.model.internet = settings.internet
        UnitsModel.shared.internet = settings.internet
        settings.internet.onTurnOn = { UnitsModel.shared.refresh(always: true) }
        notchChat.lookUp = { [settings] question, earlier, reason in
            await AskCoordinator.lookUp(question: question, earlier: earlier, reason: reason, provider: settings.makeProvider(), settings: settings)
        }
        notchChat.plan = { [weak self] question in
            if !CGPreflightScreenCaptureAccess() {
                self?.overlay.showShortAnswer("to be shown how, allow Screen Recording in Settings")
            }
            return await self?.coordinator.planForLookup(question)
        }
        notch.model.walk = { [weak self] steps in
            guard let self else { return }
            guard !coordinator.isBusy else { return overlay.showShortAnswer("one thing at a time") }
            coordinator.resumeWalkthrough(steps)
        }
        notch.model.chat = notchChat.model
        notch.model.askAbout = { [weak self] files in
            guard let self else { return }
            let here = notch.model.tab == .ask && notch.model.tool == .main
            guard notchChat.ask(about: files, from: dropRing.page(excluding: settings.blocklist), here: here) else {
                ShelfDrop.say?("still answering: drop it again in a moment", .error)
                return
            }
            if !here { notch.showLookup() }
        }
        Task.detached(priority: .utility) { _ = (PaperGrain.felt, PaperGrain.paleFelt, PaperGrain.sheet, PaperGrain.paleSheet, MatGrain.sheet, VellumGrain.clouds, VellumGrain.fibres) }
        notch.start()
        KeepAwake.shared.resume()
        ScreenSwitches.shared.restoreIcons()
        coordinator.backgroundJobs = backgroundJobs
        backgroundJobs.onDone = { [weak self] id in
            guard let self else { return }
            if let entry = backgroundJobs.entries.first(where: { $0.id == id }), let kept = entry.lookupChat {
                notchChat.take(entry.thread, as: kept, skill: nil)
            }
            SoundCues.play(.done, enabled: settings.soundCues && !settings.muted)
        }
        backgroundJobs.onChange = { [weak self] entries in
            self?.statusBar?.updateBackgroundJobs(entries)
            self?.notch.jobsChanged(entries)
            self?.announceFinished(entries)
        }
        capsules.canGoThere = { [weak self] in self.map { !$0.coordinator.isBusy } ?? false }
        capsules.onStop = { [weak self] in self?.backgroundJobs.stop($0) }
        capsules.onDismiss = { [weak self] in self?.backgroundJobs.remove($0) }
        notch.model.goToJob = { [weak self] in self?.capsules.onGoThere?($0) }
        notch.model.askJob = { [weak self] in self?.capsules.onSuggestion?($0, $1) }
        notch.model.seenJob = { [weak self] in self?.capsules.onSeen?($0) }
        notch.model.removeJob = { [weak self] id in
            guard let self else { return }
            if backgroundJobs.entries.first(where: { $0.id == id })?.job.isWorking == true { backgroundJobs.stop(id) } else { backgroundJobs.remove(id) }
        }
        capsules.onLater = { [weak self] in self?.capsules.fold($0) }
        capsules.onGoThere = { [weak self] id in
            guard let self else { return }
            // A file job: "show me!" shows the new files in Finder, and the tile is done with.
            if let made = backgroundJobs.entries.first(where: { $0.id == id })?.madeFiles, !made.isEmpty {
                NSWorkspace.shared.activateFileViewerSelecting(made)
                backgroundJobs.remove(id)
                return
            }
            // A walkthrough planned in the dock: "show me!" goes there and starts it.
            if let pending = backgroundJobs.entries.first(where: { $0.id == id })?.walkthrough {
                goThere(id) { [weak self] in self?.coordinator.resumeWalkthrough(pending) }
            } else {
                goThere(id)
            }
        }
        capsules.onSeen = { [weak self] id in
            self?.backgroundJobs.markSeen(id)
            self?.suggestNext(for: id)
        }
        capsules.onSuggestion = { [weak self] id, text in
            guard let self else { return }
            let pending = backgroundJobs.entries.first(where: { $0.id == id })?.walkthrough
            // A follow-up chip ("tell me more", a suggested question) carries on in this card's
            // own conversation, its answer in the mini-chat: it used to go back to the window,
            // ask in the main chat and, slow, land in the dock as a new task (user's report,
            // 2026-10-25). The walkthrough still needs the window.
            if text != PeelRule.walkthroughResumePrompt {
                coordinator.nextTypedIsDetailed = text == PeelRule.tellMorePrompt
                if let problem = coordinator.askInBackground(text, jobID: id) { overlay.showShortAnswer(problem) }
                return
            }
            goThere(id) { [weak self] in
                guard let self else { return }
                // Its walkthrough was planned in the dock: start it now, back where it was asked.
                if text == PeelRule.walkthroughResumePrompt, let pending { coordinator.resumeWalkthrough(pending); return }
                guard chat.isOpen else { return }
                coordinator.nextTypedIsDetailed = text == PeelRule.tellMorePrompt
                chat.model.draft = text
                coordinator.nextTypedIsSuggestion = true  // slow → back to the dock
                chat.model.send()  // as if typed: it's a follow-up in that chat
            }
        }
        capsules.onFollowUpSend = { [weak self] id, text in self?.coordinator.askInBackground(text, jobID: id) }
        capsules.onCardVoiceStart = { [weak self] in
            // Nil is success: never `?? reason`, which turned every start into a failure.
            guard let self else { return "Deckhand isn't ready." }
            return coordinator.startCardRecording()
        }
        capsules.onCardVoiceCancel = { [weak self] in self?.coordinator.cancelCardRecording() }
        capsules.cardMicrophoneLevel = { [weak self] in self?.coordinator.cardMicrophoneLevel ?? 0 }
        capsules.onCardVoiceFinish = { [weak self] in
            guard let self else { return .failure(AskCoordinator.CardVoiceError(message: "Deckhand isn't ready.")) }
            return await coordinator.finishCardRecording()
        }
        coordinator.onPeel = { [weak self] job, spoken in
            guard let self else { return [] }
            let kept = chat.model.chat ?? (spoken ? UUID() : nil)
            chat.model.chat = nil  // kept whole once its answer is in
            let messages = chat.stash()
            backgroundJobs.setChatMessages(messages, as: kept, for: job.id)
            overlay.peel(tone: job.kind.tone)
            return messages
        }
        coordinator.onPeelRefused = { [weak self] in self?.overlay.showShortAnswer("three's a crowd") }
        // Drops on the notch's shelf say how they went in the companion's pill.
        ShelfDrop.say = { [weak self] text, tone in self?.overlay.showJobResult(text, tone: tone, force: true) }
        ShelfDrop.offerPeek = { [weak self] archive in self?.offerPeek(archive) }
        PageSaver.shared.ask = { [weak self] question, done in
            guard let self else { return done(false) }
            confirm.show(question, at: overlay.companionTopLeft, confirm: "yes", cancel: "no", hint: nil, tone: .idle, answer: done)
        }
        agents.onNotice = { [weak self] notice in self?.showAgentNotice(notice) }
        wireGallery()
        ClipboardHistory.shared.start()
        CopyPreview.shared.overlay = overlay
        CopyPreview.shared.say = { [weak self] in self?.overlay.showDone("copied", for: CopyPreview.saying) }
        // The timer bubble's countdown or Pomodoro phase ended: a pill by the cursor.
        NotchTimerClock.shared.onFinish = { [weak self] text, alarm in
            guard let self else { return }
            // Alarms the user set ring whatever the sound-cues switch says.
            switch alarm {
            case .timer: notch.ringAlarm()
            case .pleasant:
                TimerSounds.ring(.pleasant)
                notch.glowCalmly()
            case .striking:
                TimerSounds.ring(.striking)
                notch.glowCalmly()
            }
            overlay.showJobResult(text, tone: .idle, force: true)
        }
        startAgentNotices()
        // Every peek opens the archive browser (MacPacker-style), however it was asked for.
        FileActions.onPeek = { archives in archives.first.map(ArchiveBrowser.shared.show) }
        // A file action from the Shelf or the drop ring: straight away (the click was the asking); a peek opens
        // the archive browser, the rest go to the dock and come back onto the shelf.
        ShelfDrop.runAction = { [weak self] request, files in
            guard let self else { return }
            Task { @MainActor in
                _ = await self.coordinator.perform(request, speak: false, files: files, quiet: request.name == "peek")
            }
        }
        ShelfDrop.act = { [weak self] option, choice, files in self?.dropRing.act(option, choice: choice, on: files) }
        dropRing.onDrag = { [weak self] in self?.notch.dragMoved() }
        dropRing.onDragEnd = { [weak self] in self?.notch.dragEnded() }
        dropRing.start()
        launcher.enabled = { [weak self] in self?.settings.launcher ?? false }
        coordinator.overlayQuietDone = { [weak self] in
            self?.overlay.endWorking()
            self?.overlay.dismissAnswer()
        }
        PadController.shared.attach(notch.model.note)
        PadController.shared.onOut = { [weak self] in self?.notch.makeRoom() }
        ClipboardHistory.shared.onText = { PadController.shared.copied($0) }
        TakeMeThere.say = { [weak self] text in self?.overlay.showHoverHint(text) }
        // Never over what it's in the middle of; the button says "Copied" either way.
        CodeBlock.onCopy = { [weak self] in
            guard let self, !overlay.looksBusy else { return }
            overlay.showJobResult("copied to Clipboard", tone: .action, force: true)
        }
        StudioModel.brain = { [weak self] in self?.settings.ollamaModel ?? "" }
        // Studio's prompter shortcuts, only while it's up: ⌃⌘P, ⌃⌘↑ ↓, ⌃⌘← →.
        // Without Screen Recording macOS gives no windows' names, so none would show: ⌘⇥ stays macOS's.
        WindowSwitcher.shared.enabled = { [weak self] in (self?.settings.windowSwitcher ?? false) && CGPreflightScreenCaptureAccess() }
        WindowPictures.shared.blocked = { [weak self] bundleID in self?.settings.blocklist.isBlocked(bundleID: bundleID) ?? true }
        if settings.windowSwitcher { WindowPictures.shared.watch() }
        escape.onSwitcher = { key in
            if case .tab = key { Glance.shared.commandUsed() }
            return WindowSwitcher.shared.handle(key)
        }
        Glance.shared.overlay = overlay
        Glance.shared.enabled = { [weak self] in self?.settings.glances ?? false }
        Glance.shared.start()
        let finisher = SentenceFinisher.shared
        finisher.enabled = { [weak self] in
            guard let self, settings.finishSentences, settings.finishOnBattery || !VisionOptions.onBatteryPower else { return false }
            return !overlay.looksBusy && !coordinator.ownsEscape
        }
        finisher.refuses = { [weak self] id in
            guard let self else { return true }
            return settings.blocklist.isBlocked(bundleID: id) || settings.finishNever.isBlocked(bundleID: id)
        }
        finisher.provider = { [weak self] in self?.settings.makeProvider() }
        finisher.remembers = { [weak self] in self?.settings.rememberWriting ?? false }
        escape.onFinish = { finisher.take($0) }
        escape.onTyped = { finisher.typed($0, isShortcut: $1) }
        escape.onPrompterKey = { code in
            let studio = StudioModel.shared
            guard studio.prompting else { return false }
            DispatchQueue.main.async {
                switch code {
                case 35: studio.togglePause()
                case 126: studio.nextCue(-1)
                case 125: studio.nextCue(1)
                case 123: studio.changeSpeed(-6)
                default: studio.changeSpeed(6)
                }
            }
            return true
        }
        // Studio's prompter hears you through the same speech model as dictation.
        VoiceFollower.transcribe = { [weak self] samples, prompt in
            guard let self, speech.isReady else { return nil }
            return try? await speech.transcribe(samples, prompt: prompt)
        }
        #if DEBUG
        // Studio from the outside, for live tests: start or stop the prompter.
        // Smart search from the outside, for live tests: "search:<question>" logs what it finds.
        DistributedNotificationCenter.default().addObserver(forName: .init("org.clickbait.debug.search"), object: nil, queue: .main) { [weak self] note in
            guard let question = note.object as? String else { return }
            MainActor.assumeIsolated {
                guard let self, let request = SmartSearch.request(in: question) else {
                    Log.app.notice("Debug search: not a search question")
                    return
                }
                let options = self.settings.visionOptions
                Task {
                    let found = await SearchIndex.shared.search(request, notchNote: "", options: options)
                    Log.app.notice("Debug search: kind \(request.kind.rawValue, privacy: .public), terms \(request.terms.joined(separator: " "), privacy: .public) → \(found.map { "[\($0.kind.rawValue)] \($0.title)" }.joined(separator: " | "), privacy: .public)")
                }
            }
        }
        // Opens Toolbox, or a tile or tool in it ("toolbox", "toolbox:desk", "toolbox:timer"): live tests.
        DistributedNotificationCenter.default().addObserver(forName: .init("org.clickbait.debug.page"), object: nil, queue: .main) { [weak self] note in
            let parts = (note.object as? String ?? "toolbox").split(separator: ":").map(String.init)
            MainActor.assumeIsolated {
                guard let self else { return }
                self.notch.debugOpen(page: parts.count > 1 ? parts[1] : nil)
            }
        }
        // Opens, clicks and pictures the live notch without the pointer (`NotchController.debugLive`).
        DistributedNotificationCenter.default().addObserver(forName: .init("org.clickbait.debug.live"), object: nil, queue: .main) { [weak self] note in
            guard let order = note.object as? String else { return }
            MainActor.assumeIsolated {
                // "ask:/a/file": as if dropped on the ring's Ask.
                if order.hasPrefix("ask:") {
                    guard let self else { return }
                    self.notchChat.ask(about: [URL(fileURLWithPath: String(order.dropFirst(4)))])
                    self.notch.showLookup()
                } else if order.hasPrefix("use:") {
                    // "use:qr": a tool clicked; "use:" ends a box being waited for.
                    if let card = ToolCard(rawValue: String(order.dropFirst(4))) { self?.notch.model.use(card) } else { WatchAreaPicker.finish(nil) }
                } else if order.hasPrefix("mark:") {  // "mark:/a.png" opens it in Mark up; "mark:" closes
                    if order.count > 5 { MarkupWindow.shared.open(URL(fileURLWithPath: String(order.dropFirst(5)))) } else { MarkupWindow.shared.close() }
                } else { self?.notch.debugLive(order) }
            }
        }
        // Every window ScreenCaptureKit lists, all Spaces, logged: tuning the switcher's filter.
        DistributedNotificationCenter.default().addObserver(forName: .init("org.clickbait.debug.windows"), object: nil, queue: .main) { _ in
            Task { @MainActor in
                guard let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false) else { return }
                for window in content.windows where window.windowLayer == 0 && window.frame.width >= 80 && window.frame.height >= 60 {
                    guard let app = window.owningApplication, NSRunningApplication(processIdentifier: app.processID)?.activationPolicy == .regular else { continue }
                    Log.app.notice("Window: \(window.isOnScreen ? "ON " : "off", privacy: .public) \(app.applicationName, privacy: .public) | \(window.title ?? "-", privacy: .public) | \(Int(window.frame.width), privacy: .public)x\(Int(window.frame.height), privacy: .public) active \(window.isActive, privacy: .public)")
                }
            }
        }
        // ⌘⇥ as if pressed, then Esc a moment later (nothing switches): live tests of the switcher.
        DistributedNotificationCenter.default().addObserver(forName: .init("org.clickbait.debug.switcher"), object: nil, queue: .main) { note in
            let go = (note.object as? String) == "go"  // "go": ⌘ let go, so it switches
            MainActor.assumeIsolated {
                _ = WindowSwitcher.shared.handle(.tab(backwards: false))
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(go ? 2.5 : 4))
                    WindowSwitcher.shared.logState()
                    _ = WindowSwitcher.shared.handle(go ? .released : .escape)
                    guard go else { return }
                    try? await Task.sleep(for: .seconds(2))
                    // The front titled window now (helpers have no title), to check the switch.
                    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
                    let top = list.first { ($0[kCGWindowLayer as String] as? Int) == 0 && !(($0[kCGWindowName as String] as? String) ?? "").isEmpty
                        && ($0[kCGWindowOwnerName as String] as? String) != "ClickBait" }
                    Log.app.notice("Switcher front now: window \(top?[kCGWindowNumber as String] as? Int ?? -1, privacy: .public) of \(top?[kCGWindowOwnerName as String] as? String ?? "?", privacy: .public)")
                }
            }
        }
        // The top of the screen under the pointer, ClickBait's own windows in, saved as a PNG
        // (the path given): live checks of what the notch and bubbles look like.
        DistributedNotificationCenter.default().addObserver(forName: .init("org.clickbait.debug.snapshot"), object: nil, queue: .main) { [weak self] note in
            guard let object = note.object as? String else { return }
            let full = object.hasSuffix("|full"), path = full ? String(object.dropLast(5)) : object
            Task { @MainActor in
                guard let self, let capture = try? await ScreenCapturer().captureDisplayUnderCursor(excluding: self.settings.blocklist, ignoreClickBait: false) else { return }
                let height = full ? capture.image.height : Int(260 * capture.backingScale)
                guard let top = capture.image.cropping(to: CGRect(x: 0, y: 0, width: capture.image.width, height: min(height, capture.image.height))),
                      let png = NSBitmapImageRep(cgImage: top).representation(using: .png, properties: [:]) else { return }
                try? png.write(to: URL(fileURLWithPath: path))
            }
        }
        // Cleaning mode on ("start", with its page open) or off ("stop"): live tests.
        DistributedNotificationCenter.default().addObserver(forName: .init("org.clickbait.debug.cleaning"), object: nil, queue: .main) { note in
            let start = (note.object as? String) == "start"
            MainActor.assumeIsolated { if start { CleaningMode.shared.start() } else { CleaningMode.shared.stop() } }
        }
        // Next Up's view of the calendar, logged: live tests.
        DistributedNotificationCenter.default().addObserver(forName: .init("org.clickbait.debug.nextup"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                Log.app.notice("Next up now: \(self.nextUp.describeNow(), privacy: .public)")
            }
        }
        // One health reading, logged: live tests.
        DistributedNotificationCenter.default().addObserver(forName: .init("org.clickbait.debug.health"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                Log.app.notice("Health now: \(self.health.describeNow(), privacy: .public)")
            }
        }
        // Uses a Capture tool ("screenshot", "recording", "text", "colour"): live tests.
        DistributedNotificationCenter.default().addObserver(forName: .init("org.clickbait.debug.tile"), object: nil, queue: .main) { note in
            guard let name = note.object as? String, let tool = CaptureTool(rawValue: name) else { return }
            MainActor.assumeIsolated { ToolHooks.capture(tool) }
        }
        // The morning greeting now, whatever the day: live tests.
        DistributedNotificationCenter.default().addObserver(forName: .init("org.clickbait.debug.morning"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                Task { await self.morning.check(force: true) }
            }
        }
        // The timer's end without waiting: the ruby notch and a sound ("timer", "pleasant", "striking").
        DistributedNotificationCenter.default().addObserver(forName: .init("org.clickbait.debug.alarm"), object: nil, queue: .main) { note in
            let kind = note.object as? String ?? "timer"
            MainActor.assumeIsolated {
                if kind == "stop" { NotchTimerClock.shared.onStopAlarm?(); return }
                let alarm: NotchTimerClock.Alarm = kind == "pleasant" ? .pleasant : kind == "striking" ? .striking : .timer
                NotchTimerClock.shared.onFinish?("debug: \(kind)", alarm)
            }
        }
        // Presses the showing card's button ("yes"/"no"): live tests of cards like peek's extract.
        DistributedNotificationCenter.default().addObserver(forName: .init("org.clickbait.debug.card"), object: nil, queue: .main) { [weak self] note in
            let yes = (note.object as? String) == "yes"
            MainActor.assumeIsolated { self?.confirm.debugAnswer(yes) }
        }
        // The shelf's "peek at it?" offer for a file, and an answer to it ("yes"/"no"): live tests.
        DistributedNotificationCenter.default().addObserver(forName: .init("org.clickbait.debug.peekoffer"), object: nil, queue: .main) { [weak self] note in
            guard let path = note.object as? String else { return }
            MainActor.assumeIsolated { self?.offerPeek(URL(fileURLWithPath: path)) }
        }
        DistributedNotificationCenter.default().addObserver(forName: .init("org.clickbait.debug.answer"), object: nil, queue: .main) { [weak self] note in
            let yes = (note.object as? String) == "yes"
            MainActor.assumeIsolated { Task { @MainActor in await self?.coordinator.resolvePending(yes) } }
        }
        // An order from the outside ("convert this to mp4"), as if typed: for live dock tests.
        DistributedNotificationCenter.default().addObserver(forName: .init("org.clickbait.debug.order"), object: nil, queue: .main) { [weak self] note in
            guard let text = note.object as? String else { return }
            MainActor.assumeIsolated {
                guard let self, let request = CommandParser.parse(text, allowedShortcuts: []) else { Log.app.notice("Debug order: not an order"); return }
                Task {
                    if let action = self.coordinator.asksFirst(request) {
                        await self.coordinator.handleOrder(action, request: request, speak: false, from: .clearOrder)
                    } else {
                        _ = await self.coordinator.perform(request, speak: false)
                    }
                }
            }
        }
        DistributedNotificationCenter.default().addObserver(forName: .init("org.clickbait.debug.studio"), object: nil, queue: .main) { note in
            let command = note.object as? String
            MainActor.assumeIsolated {
                switch command {
                case "stop": StudioModel.shared.stopPrompting()
                case "float": StudioModel.shared.floating.toggle()
                case "shrinktest":
                    // A drag shrinking the prompter, step by step: the window's centre each step.
                    Task { @MainActor in
                        let studio = StudioModel.shared
                        let start = studio.size
                        studio.resizing = true
                        for step in 0...20 {
                            studio.size = CGSize(width: start.width - Double(step) * 10, height: start.height - Double(step) * 4)
                            PrompterController.shared.resize(to: studio.size)
                            try? await Task.sleep(for: .milliseconds(30))
                            if let window = NSApp.windows.filter({ $0.isVisible && $0.level == WindowLayers.notch }).max(by: { $0.frame.height < $1.frame.height }) {
                                Log.app.notice("Studio shrink: width \(Int(studio.size.width), privacy: .public) window \(Int(window.frame.width), privacy: .public) centre \(Int(window.frame.midX), privacy: .public)")
                            }
                        }
                        studio.resizing = false
                        studio.size = start
                        PrompterController.shared.resize(to: start)
                    }
                case "snap":
                    // The prompter windows' live contents, drawn, for checking their shape.
                    for (index, window) in NSApp.windows.enumerated() where window.isVisible && window.level == WindowLayers.notch {
                        if let rep = window.contentView?.sharpRep(scale: 2),
                           let png = rep.representation(using: .png, properties: [:]) {
                            try? png.write(to: URL(fileURLWithPath: "/tmp/clickbait-window-\(index).png"))
                        }
                    }
                default: StudioModel.shared.startPrompting()
                }
            }
        }
        #endif
        // Setup's last step: a tapped suggestion is asked for real, in the chat.
        _ = NotificationCenter.default.addObserver(forName: .clickBaitAskFromSetup, object: nil, queue: .main) { [weak self] note in
            guard let question = note.object as? String else { return }
            MainActor.assumeIsolated {
                guard let self else { return }
                self.coordinator.startTypedChat(trigger: "setup")
                self.chat.model.draft = question
                self.chat.model.send()
            }
        }
        coordinator.onQuickEnding = { [weak self] text, tone, immediate in
            guard let self else { return }
            if immediate {
                overlay.showJobResult(text, tone: tone, force: true)
            } else {
                showWhenQuiet(text, tone: tone, for: .seconds(60), while: { true })
            }
        }
        #if DEBUG
        overlay.runBenchmarkIfRequested()
        runChatBenchmarkIfRequested()
        runDockBenchmarkIfRequested()
        runCardVoiceTestIfRequested()
        runNotchVoiceTestIfRequested()
        #if DEBUG
        TestDriver.runIfRequested { [unowned self] in
            TestDriver.Hooks(notch: notch, coordinator: coordinator, overlay: overlay, tutorial: tutorial,
                             backgroundJobs: backgroundJobs, chat: chat, capsules: capsules,
                             goThere: { [weak self] id in self?.capsules.onGoThere?(id) },
                             openSetup: { [weak self] in self?.onboardingWindow.show() })
        }
        #endif
        runRouteBenchIfRequested()
        runGoThereTestIfRequested()
        runMenuTestIfRequested()
        MenuMemory.learnOpenApps()
        #if DEBUG
        runGuidanceTestIfRequested()
        #endif
        if ProcessInfo.processInfo.environment["CLICKBAIT_TEST_NOTCH"] != nil {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(2))
                let env = ProcessInfo.processInfo.environment
                Log.app.notice("Notch test: collapsed \(self.notch.model.state == .collapsed, privacy: .public), notch \(self.notch.model.notch.map { "\($0)" } ?? "none", privacy: .public)")
                if env["CLICKBAIT_TEST_NOTCH_HUD"] != nil {
                    Log.app.notice("Notch test: HUD \(self.notch.debugHUD(), privacy: .public)")
                    return
                }
                let hover = await self.notch.debugHover()
                Log.app.notice("Notch test: hover \(hover, privacy: .public)")
                if let folder = env["CLICKBAIT_TEST_NOTCH_RENDER"] { self.notch.debugRender(to: folder) }
                Log.app.notice("Notch test: \(self.notch.debugOpen(), privacy: .public)")
                try? await Task.sleep(for: .seconds(0.7))
                Log.app.notice("Notch test: open frame \(self.notch.debugFrame, privacy: .public)")
                self.notch.debugClose()
                try? await Task.sleep(for: .seconds(1))
                Log.app.notice("Notch test: closed → \(String(describing: self.notch.model.state), privacy: .public), frame \(self.notch.debugFrame, privacy: .public)")
            }
        }
        #endif
        overlay.onDismiss = { [weak self] in self?.coordinator.answerDismissed() }
        // Esc in other apps: taken only while ClickBait is busy, so it never reaches
        // both. Esc typed in ClickBait's own chat comes through overlay.onEscape below.
        // Esc is ClickBait's only while it is (or looks) busy, and then it never reaches the
        // app in front (it can't close a dialog or a window, or leave full screen). It stops
        // ClickBait and puts the companion back to idle blue; nothing else. Background jobs
        // carry on. Idle, Esc passes through untouched.
        escape.isBusy = { [weak self] in
            guard let self else { return false }
            return coordinator.ownsEscape || overlay.looksBusy || confirm.isShowing || readyPillShown || ScreenSwitches.shared.choosing
                || coordinator.isCardRecording || Glance.shared.isOpen
        }
        escape.onEscape = { [weak self] in _ = self?.overlay.onEscape?() }
        escape.onEscapeSeen = { [weak self] in self?.notch.escapePressed() }
        escape.onTypeToAsk = { [weak self] in self?.coordinator.startTypedChat() }
        coordinator.onChatOpenForTyping = { [weak self] in
            guard let self else { return }
            overlay.endGuide()
            chat.openForTyping(logoAt: invokedPoint ?? overlay.companionTriangleCenter)
        }
        coordinator.onChatFoldAway = { [weak self] in
            guard let self, chat.isInUse else { return false }
            closeChat()
            return true
        }
        // The chat stays up across apps until it's closed with ✕ or Esc (user's ask,
        // 2026-10-25): it used to hide while another app was in front. It goes along with the
        // app in front (as for a walkthrough), so a follow-up is about what's in front now.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            // Each app's menus are learnt as it comes to the front, for when it later won't share them.
            if app.processIdentifier != ProcessInfo.processInfo.processIdentifier { MenuMemory.learn(pid: app.processIdentifier) }
            MainActor.assumeIsolated {
                guard let self else { return }
                self.chat.adopt(app)
            }
        }
        // Two pills: "answer's ready in Safari" rides with the companion; below it, where
        // it appeared, [let's see!] [later.] stays put. Both fade if ignored.
        chat.onReadyWhileAway = { [weak self] appName in
            guard let self else { return }
            overlay.showReadyNote("answer's ready in \(appName)", for: .seconds(10))
            guard !confirm.isShowing else { return }  // never over a question being asked
            let below = overlay.companionTopLeft
            readyPillShown = true
            confirm.show("", at: CGPoint(x: below.x, y: below.y - 30), confirm: "let's see!", cancel: "later.",
                         hint: nil, tone: .idle, waitTime: .seconds(10)) { [weak self] seeIt in
                guard let self else { return }
                readyPillShown = false
                if seeIt {
                    overlay.clearShortAnswer()  // both pills go
                    chat.homeApp?.activate()  // the chat is there, where it was
                }
            }
        }
        // Went back on their own: the offer has done its job.
        chat.onBackHome = { [weak self] in
            guard let self else { return }
            overlay.clearShortAnswer()  // "answer's ready in …" has done its job too
            guard readyPillShown else { return }
            readyPillShown = false
            confirm.hide()
        }
        coordinator.onInvoked = { [weak self] in
            guard let self else { return }
            let point = overlay.companionTriangleCenter
            invokedPoint = point
            chat.invoked(at: point)
        }
        escape.start()

        // Esc, in layers: stop what's happening; else stop pointing; else close the chat.
        overlay.onEscape = { [weak self] in
            guard let self else { return false }
            if Glance.shared.isOpen {
                Glance.shared.fold()
                return true
            }
            if ScreenSwitches.shared.choosing {
                ScreenSwitches.shared.stopChoosing()
                return true
            }
            if coordinator.isCardRecording {  // Esc stops a voice recording (dropped, not asked)
                coordinator.dropCardRecording(reason: "Esc")
                return true
            }
            if readyPillShown {  // Esc on "let's see! / later." means later.
                readyPillShown = false
                confirm.hide()
                return true
            }
            var stopped = coordinator.stopActivity()
            // A card still up (stopActivity answers its own): Esc is "no".
            if confirm.isShowing { confirm.cancel(); stopped = true }
            if stopped || overlay.looksBusy {
                overlay.resetToIdle()
                return true
            }
            guard chat.isOpen else { return false }
            closeChat()
            return true
        }
        chat.companionPoint = { [weak self] in self?.overlay.companionTriangleCenter ?? NSEvent.mouseLocation }
        chat.companion = .init(leave: { [weak self] in self?.overlay.becomeChat() },
                               spawn: { [weak self] in self?.overlay.spawnCompanion() },
                               land: { [weak self] in self?.overlay.setRingOpen(false, from: $0) })
        chat.model.onSend = { [weak self] text, use in
            guard let self else { return }
            // Your bubble at once and the dots under it, the chat staying where it is, as Lookup's
            // does (user's ask, 2026-12-27): it used to tuck away until the answer came.
            chat.model.addUser(text, use: use)
            chat.model.isBusy = true
            SoundCues.play(.sent)
            guard coordinator.sendTyped(text, with: use) else {  // refused without a word: yours to send again
                chat.model.messages.removeLast()
                chat.model.draft = (use.flatMap { $0.typed ? "/\($0.name) " : nil } ?? "") + (use?.onLast == true ? "" : text)
                chat.model.isBusy = false
                return
            }
        }
        chat.model.onClear = { [weak self] in
            guard let self else { return }
            keepInLookup()
            if chat.model.chat != nil { chat.model.chat = UUID() }
            overlay.endGuide()
            coordinator.newChat()
            chat.model.messages = []
            chat.model.skill = nil
            chat.model.doing = nil
            chat.model.isBusy = false
        }
        // Once this turn is over: its finds and sources come just after the answer.
        chat.model.onSettled = { [weak self] in
            guard let id = self?.chat.model.chat else { return }
            Task { @MainActor in if self?.chat.model.chat == id { self?.keepInLookup() } }
        }
        chat.model.internet = settings.internet
        // The question again, from the web this time; the button says when it switches Internet Mode on.
        chat.model.onLookUp = { [weak self] in
            guard let self, !chat.model.isBusy else { return }
            let asked = chat.model.messages.filter { $0.role == .user }.map(\.text)
            guard let question = asked.last(where: WebLookup.hasSubject) ?? asked.last else { return }
            if !settings.internet.isOn { settings.internet.toggle() }
            chat.model.onSend?(WebLookup.explicitlyAsks(question) ? question : "Look up: \(question)", nil)
        }
        coordinator.takesHarderThinking = { [weak self] in
            guard let self, chat.isOpen, chat.model.thinksHarder else { return false }
            chat.model.thinksHarder = false
            return true
        }
        coordinator.lastingSkill = { [weak self] in self?.chat.isOpen == true ? self?.chat.model.skill : nil }
        coordinator.markSkill = { [weak self] use in
            guard let self else { return use }
            chat.model.doing = use.checking
            return await chat.model.mark(use)
        }
        coordinator.isChatShowing = { [weak self] in self?.chat.isShowing ?? false }
        coordinator.onChatDoing = { [weak self] in self?.chat.model.doing = $0 }
        chat.model.onClose = { [weak self] in self?.closeChat() }
        // C5: keep a line (Remember) or the whole chat (Save) — only on the user's click.
        // C5: keep a line (Remember) or the whole chat (Save), in either chat.
        wireKeep(chat.model)
        wireKeep(notchChat.model)
        coordinator.onChatOpen = { [weak self] firstMessage in
            guard let self else { return }
            overlay.endGuide()
            // Opens tucked, where the hotkey was pressed; grows out when the answer starts.
            chat.open(logoAt: invokedPoint ?? overlay.companionTriangleCenter, tucked: true)
            keepIfSpoken()
            chat.model.addUser(firstMessage)
            chat.model.isBusy = true
        }
        coordinator.onChatUserMessage = { [weak self] message in
            guard let self else { return }
            overlay.endGuide()
            keepIfSpoken()
            // Typed: its bubble is there already.
            if let last = chat.model.messages.last, last.role == .user, last.text == message || last.tag != nil {} else { chat.model.addUser(message) }
            chat.model.isBusy = true
        }
        confirm.onAnswer = { [weak self] yes in self?.coordinator.answerConfirmation(yes) }
        coordinator.onConfirmRequest = { [weak self] question in
            guard let self else { return }
            SoundCues.play(.needsYou, enabled: settings.soundCues && !settings.muted)
            readyPillShown = false  // a real question replaces the offer
            coordinator.answerOffer(false)
            confirm.show(question, at: overlay.companionTopLeft)
        }
        coordinator.onConfirmEnd = { [weak self] in self?.confirm.hide() }
        // Before a walkthrough: [show me!] / [show me in Safari!] and ✕, lavender, staying
        // put. ✕, Esc or 8 s without a click: the steps are written in the chat instead.
        coordinator.onTutorialOffer = { [weak self] label in
            guard let self else { return }
            readyPillShown = false
            confirm.show("", at: overlay.companionTopLeft, confirm: label, cancel: "✕", hint: nil,
                         tone: .tutorial, waitTime: .seconds(8)) { [weak self] yes in
                self?.coordinator.answerOffer(yes)
            }
        }
        coordinator.onStepsWritten = { [weak self] text in
            guard let self, chat.isOpen else { return }
            chat.model.setAssistant(text)
            chat.model.isBusy = false
            chat.untuck()
        }
        coordinator.onReminderDayRequest = { [weak self] question, options, hint in
            guard let self else { return }
            readyPillShown = false
            coordinator.answerOffer(false)
            confirm.showChoice(question, options: options, at: overlay.companionTopLeft, hint: hint,
                               datePicker: true) { [weak self] answer in
                switch answer {
                case .option(let index): self?.coordinator.answerReminderChoice(index)
                case .date(let date): self?.coordinator.answerReminderDate(date)
                case .timedOut: self?.coordinator.answerReminderChoice(nil)
                }
            }
        }
        coordinator.onStopped = { [weak self] in
            guard let self, chat.model.isBusy else { return }
            // Stopped (Esc): the chat waits no longer, even parked out of sight (left busy, it
            // ignored the next question: test drive, 2026-10-24).
            guard chat.isOpen else { chat.model.isBusy = false; return }
            chat.model.setAssistant(chat.model.messages.last?.role == .assistant ? (chat.model.messages.last?.text ?? "") + " …(stopped)" : "Stopped.")
            chat.model.isBusy = false
            chat.untuck()
        }
        // Replies to typed orders, notes and questions ("Added to Reminders…", a "Do it?")
        // are said by a pill or card: kept in the conversation, the chat stays aside.
        coordinator.onChatReply = { [weak self] text in
            guard let self else { return }
            chat.model.setAssistant(text)
            chat.model.isBusy = false
            if chat.isShowing { return }  // read there, as in Lookup
            chat.park()
            // Not over a green result already saying it, nor next to a card asking it, nor
            // when the notch shows the conversation.
            if !overlay.isShowingWords, !confirm.isShowing, !chat.hostedInNotch { overlay.showShortAnswer(text) }
        }
        coordinator.onChatSource = { [weak self] credit in
            guard let self, chat.isOpen,
                  let last = chat.model.messages.last(where: { $0.role == .assistant }),
                  !last.text.contains(credit) else { return }
            chat.model.replaceLastAssistant(last.text + "\n\n" + credit)
        }
        coordinator.onChatWeb = { [weak self] pages, offers in
            guard let self, chat.isOpen else { return }
            if offers { chat.model.offerLookUp() } else { chat.model.setSources(pages) }
        }
        coordinator.onChatError = { [weak self] message in
            guard let self else { return }
            chat.model.addError(message)
            chat.model.isBusy = false
            if chat.isShowing { return }
            chat.park()
            overlay.show(.error(message))
        }
        coordinator.onChatClose = { [weak self] in
            self?.overlay.endGuide()
            self?.keepInLookup()
            self?.chat.close()
            self?.chat.hostedInNotch = false
        }
        coordinator.onStateChange = { [weak self, weak statusBar] state in
            statusBar?.update(for: state)
            // A tap's explanation, still undoable by a second tap: not shown yet.
            if state == .thinking, self?.coordinator.isExplainProvisional == true { return }
            // Red snip thinking lasts until the answer (the coordinator ends it); a problem or a
            // new question ends it too.
            switch state {
            case .error, .listening: self?.overlay.setSnipAnswering(false)
            default: break
            }
            self?.overlay.show(state)
            // Never left tucked away: once nothing is in progress (or it failed), it's back.
            if let self, chat.isTucked, !chat.isParked {
                switch state {
                case .error: chat.park()  // the error is a pill
                case .idle where !coordinator.isBusy: chat.untuck()
                default: break
                }
            }
        }
        coordinator.onTranscript = { [weak self, weak statusBar] text in
            statusBar?.showHeard(text)
            self?.overlay.show(.thinking, heard: text)
        }
        coordinator.tutorial = tutorial
        overlay.onClick = { [weak self] point in self?.tutorial.noteClick(point) }
        tutorial.speak = { [weak self] text in self?.coordinator.speaker.speak(text, force: true) }
        tutorial.onChecklist = { [weak self] text in
            guard let self, chat.isOpen, !coordinator.walkthroughInLookup else { return }
            chat.model.replaceLastAssistant(text)
            chat.model.isBusy = false
            chat.untuck()  // a tutorial's checklist is the answer: show it now
        }
        stepTracker.notchOpen = { [weak self] in self?.notch.model.state == .expanded }
        stepTracker.onStop = { [weak self] in _ = self?.overlay.onEscape?() }
        tutorial.onSteps = { [weak self] in self?.stepTracker.show($0) }
        coordinator.onSetupFinished = { [weak self] in self?.overlay.clearWorking() }
        coordinator.onTutorialPlanning = { [weak self] planning in self?.overlay.tutorialPlanning(planning) }
        tutorial.onFinished = { [weak self] message in
            // Finished or stopped, the walkthrough no longer holds its chat: what's typed next is
            // asked (left busy, it was ignored: test drive, 2026-10-24).
            self?.chat.model.isBusy = false
            guard let self, let message else { return }
            // A tutorial that opened another app offers the way back (ignored = stay).
            if message == TutorialController.finishedMessage, let home = coordinator.tutorialReturnApp, !home.isTerminated,
               NSWorkspace.shared.frontmostApplication?.processIdentifier != home.processIdentifier {
                confirm.show("done! back to \(home.localizedName ?? "where you were")?", at: overlay.companionTopLeft,
                             confirm: "Back", cancel: "Stay", hint: nil, tone: .tutorial) { [weak self] back in
                    guard back, let self else { return }
                    let place = coordinator.tutorialReturnPlace
                    Task { @MainActor in
                        await self.returnTo(home, title: place?.title, frame: place?.frame, tab: await place?.tab?.value)
                    }
                }
            }
            if chat.isOpen, !coordinator.walkthroughInLookup, let last = chat.model.messages.last(where: { $0.role == .assistant }) {
                chat.model.replaceLastAssistant(last.text + "\n\n" + message)
            } else if message != TutorialController.finishedMessage {
                overlay.show(.error(message))
            }
        }
        coordinator.onPointersRefined = { [weak self] pointers in self?.overlay.retarget(pointers) }
        coordinator.onInstantPointer = { [weak self] pointers in
            self?.chat.park()  // it may be over what's pointed at
            self?.overlay.guide(to: pointers)
        }
        overlay.levelSource = { [weak coordinator] in coordinator?.microphoneLevel ?? 0 }
        coordinator.onSnipMarking = { [weak self] marking in self?.overlay.setSnipping(marking) }
        coordinator.onSnipAnswering = { [weak self] on in self?.overlay.setSnipAnswering(on) }
        coordinator.onExplaining = { [weak self] selected in self?.overlay.showExplaining(selected) }
        coordinator.onPartialAnswer = { [weak self] partial in
            guard let self else { return }
            chat.model.setAssistant(partial)
            // Back once the answer is more than a pill can say (a full sentence past the pill
            // length, or a second sentence): the rest streams in view. Short replies and
            // pointing never bring it back.
            if chat.isTucked {
                var splitter = SentenceSplitter()
                let sentences = splitter.feed(partial).count
                if sentences >= 2 || (sentences >= 1 && partial.count > PillText.maxLength) { chat.untuck() }
            }
        }
        coordinator.onActionStarted = { [weak self] message in self?.overlay.showWorking(message) }
        coordinator.onActionDone = { [weak self] message in self?.overlay.showDone(message) }
        coordinator.onSearchResults = { [weak self] items in self?.chat.model.setResults(items) }
        NotificationCenter.default.addObserver(forName: .clickBaitForgetResult, object: nil, queue: .main) { [weak self] note in
            guard let id = note.object as? String else { return }
            MainActor.assumeIsolated {
                self?.chat.model.removeResult(id)
                self?.coordinator.lastSearchResults.removeAll { $0.id == id }
            }
        }
        NotificationCenter.default.addObserver(forName: .clickBaitListenAgain, object: nil, queue: .main) { [weak self] note in
            guard let text = note.object as? String else { return }
            MainActor.assumeIsolated {
                self?.coordinator.speaker.stop()
                self?.coordinator.speaker.speak(text, force: true)
            }
        }
        coordinator.onAnswer = { [weak self, weak statusBar] response, pointers in
            statusBar?.showAnswer(response.speech, pointers: pointers.map { "\($0.label) at \($0.quartz)" })
            guard let self else { return }
            // Pointing, or a few friendly words: the companion says it; the chat isn't needed.
            let short = PillText.fits(response.speech, code: response.code)
            let pillSays = short || !pointers.isEmpty
            if chat.isOpen {
                // Final text, with any code as a block, over the streamed one: while still busy
                // (set not busy first, it was added again below the streamed copy: the answer
                // showed twice, user's report 2026-10-25).
                chat.model.setAssistant(response.displayText)
                if !pillSays {
                    chat.untuck()
                } else if chat.isTucked || !pointers.isEmpty {
                    chat.park()  // kept in the conversation; a long answer brings it back
                }
            }
            // The answer is in: the chat waits no longer, open or parked out of sight (a pointing
            // answer parks it first, and left busy it ignored the next question: test drive).
            chat.model.isBusy = false
            if chat.isShowing, coordinator.state != .speaking { SoundCues.play(.answered) }
            // Already pointing (instantly, before the model): don't start over. The reply's
            // own few words label the pointer when they fit ("Share's up here!").
            if !pointers.isEmpty {
                if !coordinator.pointedInstantly { overlay.guide(to: pointers, label: short ? response.speech : nil) }
            } else if short, !(chat.isOpen && !chat.isTucked) {
                overlay.showShortAnswer(response.speech)
            }
        }
        hotkey.start()
        TextReader.warmUp()
        // Models load now and stay loaded while ClickBait runs (no reload after a break).
        let provider = settings.makeProvider()
        Task.detached(priority: .utility) { await provider.warmUp() }
        speech.loadIfInstalled()
        if let member = CrewVoice.member(in: settings.voiceIdentifier) {
            Task.detached(priority: .utility) { await CrewEngine.shared.warmUp(member) }
        }
        if let voice = KokoroVoice.name(in: settings.voiceIdentifier), KokoroVoice.isInstalled {
            Task.detached(priority: .utility) { await KokoroEngine.shared.warmUp(voice: voice) }
        }

        permissions.forgetOldBuild()
        logPermissions()
        // Setup no longer opens by itself (user's ask, 2026-12-25: to be reworked); it's in the menu.
    }

    /// Two copies would mean two menu bar icons and two hotkey listeners. The newest
    /// launch wins, so Xcode's ⌘R replaces an already-running build.
    private func terminateOtherInstances() {
        guard let bundleID = Bundle.main.bundleIdentifier else { return }
        let currentPID = ProcessInfo.processInfo.processIdentifier
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
        where app.processIdentifier != currentPID {
            app.terminate()
        }
    }

    private func logPermissions() {
        for kind in PermissionKind.allCases {
            Log.app.notice("Permission \(kind.title, privacy: .public): \(String(describing: self.permissions.status(of: kind)), privacy: .public)")
        }
    }

    /// The first time a done card opens: ask for its "suggested next:" pills.
    private func suggestNext(for id: UUID) {
        guard let entry = backgroundJobs.entries.first(where: { $0.id == id }), entry.suggestions == nil,
              entry.walkthrough == nil, entry.job.kind != .files,  // their one next step is "show me!"
              case .done = entry.job.status, !askingSuggestions.contains(id) else { return }
        askingSuggestions.insert(id)
        let question = entry.job.question, answer = entry.job.answer
        let isSnip = entry.job.kind == .snip
        Task { @MainActor [weak self] in
            guard let self else { return }
            let suggestions = await coordinator.suggestNext(question: question, answer: answer)
            askingSuggestions.remove(id)
            // A snip's card always offers the full explanation first (user's ask, 2026-10-25).
            let more = isSnip ? [PeelRule.tellMorePrompt] : []
            // Slow or unusable: none this time; the next opening asks again (a snip still gets "tell me more").
            if let suggestions { backgroundJobs.setSuggestions(more + suggestions.prefix(isSnip ? 1 : 2), for: id) }
            else if isSnip { backgroundJobs.setSuggestions(more, for: id) }
        }
    }

    /// A job that has just finished shows its summary once by the companion (the result
    /// pill), waiting while ClickBait is busy (listening, thinking, speaking), pointing or
    /// touring, or walking through something; given up after 2 minutes.
    private func announceFinished(_ entries: [BackgroundJobs.Entry]) {
        for job in DonePill.news(in: entries.map(\.job), announced: &announcedJobs) {
            guard case .done(let summary) = job.status else { continue }
            let id = job.id
            let tone = job.kind.tone
            // Not the answer: a short note that it's done, fitting the task (`DonePill`); the
            // card has the answer. The morning card keeps its greeting.
            let headline: String
            if job.question == "Good morning" {
                headline = job.answer.isEmpty ? summary : JobSummary.headline(from: job.answer)
            } else {
                headline = DonePill.line(for: DonePill.task(kind: job.kind, question: job.question, answer: job.answer),
                                         after: lastDoneLine)
                lastDoneLine = headline
            }
            showWhenQuiet(headline, tone: tone, for: .seconds(120), while: { [weak self] in
                self?.backgroundJobs.entries.contains(where: { $0.id == id && !$0.job.isWorking }) ?? false  // gone, or asked something more
            })
        }
    }

    /// Shows a result pill once nothing else is being said, pointed at or walked through;
    /// given up after `limit`, or as soon as `stillWanted` says no.
    private func showWhenQuiet(_ text: String, tone: CompanionTone, for limit: Duration, while stillWanted: @escaping () -> Bool) {
        Task { @MainActor [weak self] in
            let deadline = ContinuousClock.now + limit
            while let self, ContinuousClock.now < deadline {
                guard stillWanted() else { return }
                if !coordinator.isBusy, !overlay.isGuiding, !overlay.isTutoring, !overlay.isShowingWords, !ScreenSwitches.shared.presenting {
                    overlay.showJobResult(text, tone: tone)
                    Log.app.notice("Job done: said so by the companion")
                    return
                }
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    /// The gallery's Watch page, and the nearby Macs and cards wired up beside it.
    private func wireGallery() {
        ConfirmController.notchFrames = { [weak self] in self?.notch.visibleFrames ?? [] }
        NearbyMacs.shared.ask = { [weak self] question, answer in
            guard let self else { return answer(false) }
            confirm.show(question, at: overlay.companionTopLeft, confirm: "accept", cancel: "no",
                         hint: nil, tone: .action, waitTime: .seconds(60)) { answer($0) }
        }
        NearbyMacs.shared.onReceived = { [weak self] from, files in
            guard let self else { return }
            SoundCues.play(.done, enabled: settings.soundCues && !settings.muted)
            overlay.showJobResult("got \(files.count == 1 ? "1 file" : "\(files.count) files") from \(from) ✓ in Downloads", tone: .idle, force: true)
            NSWorkspace.shared.activateFileViewerSelecting(files)
        }
        NearbyMacs.shared.start()
        AppVolumeMixer.shared.startHeadphoneGuard()
        health.enabled = { [weak self] in self?.settings.healthAlerts ?? false }
        health.say = { [weak self] text in
            guard !ScreenSwitches.shared.presenting else { return }
            self?.overlay.showJobResult(text, tone: .error, force: true)
        }
        health.start()
        nextUp.show = { [weak self] text, button, action in
            guard let self, !ScreenSwitches.shared.presenting else { return }
            confirm.show(text, at: overlay.companionTopLeft, confirm: button, cancel: "later",
                         hint: nil, tone: .idle, waitTime: .seconds(60)) { yes in if yes { action() } }
        }
        nextUp.start()
        UndoHistory.shared.start()
        ToolHooks.say = { [weak self] text in self?.overlay.showJobResult(text, tone: .idle, force: true) }
        ToolHooks.allow = { [weak self] kind in self?.permissions.request(kind) }
        ToolHooks.paste = { [weak self] text in
            guard let self else { return }
            guard AXInspector.isTrusted else {  // macOS drops the ⌘V without it
                Clipboard.copy(text)
                overlay.showJobResult("copied · ⌘V to paste", tone: .idle, force: true)
                return
            }
            notch.makeRoom()
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(300))  // the keyboard back with the app in front
                Clipboard.paste(text)
            }
        }
        ScreenRecorder.shared.onSaved = { [weak self] file in
            self?.overlay.showJobResult("saved the recording ✓ on the Desktop", tone: .action, force: true)
            NSWorkspace.shared.activateFileViewerSelecting([file])
        }
        ScreenRecorder.shared.onProblem = { [weak self] text in self?.overlay.showJobResult(text, tone: .error, force: true) }
        ToolHooks.tool = { [weak self] action in
            guard let self else { return }
            switch action {
            case .note:
                notch.makeRoom()
                PostItNotes.shared.add()
            case .markup:
                guard let file = Screenshots.latest() else { return ToolHooks.say("take a screenshot first, then mark it up") }
                notch.makeRoom()
                MarkupWindow.shared.open(file)
            }
        }
        ToolHooks.snipWatch = { [weak self] in
            guard let self else { return }
            guard CGPreflightScreenCaptureAccess() else {
                permissions.request(.screenRecording)
                overlay.showJobResult("allow Screen Recording to snip, then reopen Deckhand", tone: .error, force: true)
                return
            }
            notch.makeRoom()
            WatchAreaPicker.pick(hint: "Drag over the part you want to watch  ·  Esc to cancel") { [weak self] area in
                Task { @MainActor in
                    guard let self else { return }
                    if let area, let problem = await MonitorModel.shared.watch(area, blocklist: self.settings.blocklist) {
                        self.overlay.showJobResult(problem, tone: .error, force: true)
                    }
                    self.notch.showWatch()
                }
            }
        }
        WatchAreaPicker.dragHint = { [weak self] words in
            if let words { self?.overlay.showReadyNote(words, for: .seconds(120)) } else { self?.overlay.clearShortAnswer() }
        }
        ScreenSwitches.shared.onChoosing = { [weak self] on in
            guard on else { self?.overlay.clearShortAnswer(); return }
            self?.notch.makeRoom()
            self?.overlay.showReadyNote("click the window to focus on", for: .seconds(3))
        }
        // Not over an answer, or while presenting.
        ScreenSwitches.shared.onLit = { [weak self] in
            guard !ScreenSwitches.shared.presenting else { return }
            self?.overlay.showHoverHint(nil)
            self?.overlay.showJobResult("locked in", tone: .action, for: .seconds(1.2))
        }
        ScreenSwitches.shared.onAiming = { [weak self] on in
            self?.overlay.showHoverHint(on && !ScreenSwitches.shared.presenting ? "click the window to focus on" : nil, for: .seconds(1.5))
        }
        ToolHooks.capture = { [weak self] tool in
            guard let self else { return }
            notch.makeRoom()
            switch tool {
            case .screenshot:
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(400))  // the notch out of the picture
                    do {
                        let said = try await Screenshots.take(.area, blocklist: self.settings.blocklist, ignoreClickBait: true)
                        self.overlay.showJobResult(said, tone: .action, force: true)
                    } catch {
                        self.overlay.showJobResult(error.localizedDescription, tone: .error, force: true)
                    }
                }
            case .recording:
                Task { @MainActor in
                    if ScreenRecorder.shared.recording { await ScreenRecorder.shared.stop() } else { await ScreenRecorder.shared.start(blocklist: self.settings.blocklist) }
                }
            case .text:
                WatchAreaPicker.pick { [weak self] area in
                    guard let self, let area else { return }
                    Task { @MainActor in
                        guard let image = await ScreenArea.picture(of: area, blocklist: self.settings.blocklist),
                              let found = await ScreenArea.copyableText(in: image) else {
                            self.overlay.showJobResult("no text there", tone: .error, force: true)
                            return
                        }
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(found.text, forType: .string)
                        let words = found.text.split(whereSeparator: \.isWhitespace).count
                        self.overlay.showJobResult(found.isCode ? "copied the code: \(found.text.prefix(40))" : "copied \(words == 1 ? "1 word" : "\(words) words") ✓",
                                                   tone: .action, force: true)
                    }
                }
            case .qr:
                WatchAreaPicker.pick(hint: "Drag a box round the QR code  ·  Esc to cancel") { [weak self] area in
                    guard let self, let area else { return }
                    Task { @MainActor in
                        guard let image = await ScreenArea.picture(of: area, blocklist: self.settings.blocklist), let code = ScreenArea.code(in: image) else {
                            self.overlay.showJobResult("no QR code there", tone: .error, force: true)
                            return
                        }
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(code, forType: .string)
                        guard let link = ScreenArea.link(in: code) else {
                            self.overlay.showJobResult("copied the code: \(code.prefix(40))", tone: .action, force: true)
                            return
                        }
                        self.confirm.show("copied the link. open \(link.site)?", at: self.overlay.companionTopLeft, confirm: "open", cancel: "no",
                                          hint: nil, tone: .idle) { yes in if yes { NSWorkspace.shared.open(link.url) } }
                    }
                }
            case .colour:
                NSColorSampler().show { [weak self] colour in
                    guard let self, let colour, let text = ColourText.describe(colour) else { return }
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text.hex, forType: .string)
                    overlay.showJobResult("copied \(text.hex) · \(text.rgb)", tone: .idle, force: true)
                }
            }
        }
    }

    /// Claude Code and Codex notices (user's ask, 2026-11-02). Asked once, the first launch after
    /// this arrived, whether to add the hooks; the switch in Settings adds or removes them after.
    private func startAgentNotices() {
        if !settings.agentNoticesAsked {
            settings.agentNoticesAsked = true
            let alert = NSAlert()
            alert.messageText = "Tell you when Claude Code or Codex needs you?"
            alert.informativeText = "Deckhand shows a pill by the cursor when Claude Code needs you or finishes, and when Codex finishes. For Claude Code it adds two small hooks to its settings (~/.claude/settings.json), beside your own; switching this off in Settings takes them out. Nothing is sent anywhere."
            alert.addButton(withTitle: "Turn on")
            alert.addButton(withTitle: "Not now")
            NSApp.activate()
            settings.agentNotices = alert.runModal() == .alertFirstButtonReturn
        }
        startObservingAgentSetting()
    }

    /// Applies the switch now and again whenever it changes.
    private func startObservingAgentSetting() {
        applyAgentNotices()
        withObservationTracking { _ = settings.agentNotices } onChange: { [weak self] in
            Task { @MainActor in self?.startObservingAgentSetting() }
        }
    }

    private func applyAgentNotices() {
        if settings.agentNotices {
            if !AgentHookInstaller.isInstalled { AgentHookInstaller.install() }
            agents.start()
        } else {
            agents.stop()
            AgentHookInstaller.remove()
        }
    }

    /// Terminal's tab on `tty` selected, its window in front, Terminal active. `tty` is checked
    /// well-formed (`AgentNotice`), so it's safe inside the script.
    private static func bringTerminalTab(_ tty: String) {
        let script = """
            tell application "Terminal"
                repeat with w in windows
                    repeat with t in tabs of w
                        if tty of t is "/dev/\(tty)" then
                            set selected of t to true
                            set index of w to 1
                        end if
                    end repeat
                end repeat
                activate
            end tell
            """
        var error: NSDictionary?
        NSAppleScript(source: script)?.executeAndReturnError(&error)
        if let error { Log.app.error("Go there: \(error, privacy: .public)") }
    }

    /// By the cursor (user's rule: notices at the companion), over the terminal it runs in too
    /// (user's ask, 2026-12-25). "Needs you" is a card whose [go there] brings that app forward,
    /// or a pill when it's already in front; "finished" is a pill.
    private func showAgentNotice(_ notice: AgentNotice) {
        guard !ScreenSwitches.shared.presenting else { return }
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        if notice.app == nil, notice.tool == .codex, front == "com.openai.codex" { return }
        Log.app.notice("Agent notice: \(notice.toolName, privacy: .public) \(String(describing: notice.kind), privacy: .private)")
        let tone: CompanionTone = notice.tool == .claude ? .claude : .codex
        switch notice.kind {
        case .finished:
            SoundCues.play(.done, enabled: settings.soundCues && !settings.muted)
            overlay.showJobResult(notice.line, tone: tone, force: !coordinator.isBusy)
        case .needsYou(let detail):
            SoundCues.play(.needsYou, enabled: settings.soundCues && !settings.muted)
            guard !coordinator.isBusy, coordinator.pendingAction == nil, let app = notice.app, app != front,
                  let running = NSRunningApplication.runningApplications(withBundleIdentifier: app).first else {
                overlay.showJobResult(notice.line, tone: tone, force: true)
                return
            }
            confirm.show(notice.line, at: overlay.companionTopLeft, confirm: "go there", cancel: "later",
                         hint: detail, tone: tone, waitTime: .seconds(15)) { yes in
                guard yes else { return }
                // Terminal: that very tab, on whichever display its window is (user's ask, 2026-11-02).
                if app == "com.apple.Terminal", let tty = notice.tty {
                    Self.bringTerminalTab(tty)
                } else {
                    running.activate()
                }
            }
        }
    }

    /// "peek at it?" by the companion for an archive dropped on the shelf: an offer in the idle
    /// look, answered by click, "peek" or "yes"; never twice for one file. Taken, it turns green
    /// while it looks (the working pill), then the contents with an extract button.
    private func offerPeek(_ archive: URL) {
        guard !offeredPeeks.contains(archive), coordinator.offerPeek(archive) else { return }
        offeredPeeks.insert(archive)
        confirm.show("peek at it?", at: overlay.companionTopLeft, confirm: "peek", cancel: "not now",
                     hint: "or say “peek”", tone: .idle, waitTime: .seconds(8)) { [weak self] yes in
            Task { @MainActor in await self?.coordinator.resolvePending(yes) }
        }
    }

    /// A taken peek: the contents in a green card with an extract button (straight to the
    /// dock, being the answer it asked for).
    /// `then`: once the chat is open in the home context (a clicked suggestion is sent then).
    private func goThere(_ id: UUID, then: (() -> Void)? = nil) {
        guard !coordinator.isBusy,
              let entry = backgroundJobs.entries.first(where: { $0.id == id }),
              case .done = entry.job.status else { return }
        let job = entry.job
        var messages = entry.chatMessages
        if messages.isEmpty {
            messages.append(ChatModel.Message(role: .user, text: job.question))
            if !job.answer.isEmpty { messages.append(ChatModel.Message(role: .assistant, text: job.answer)) }
        }

        var homeApp = job.homePID.flatMap { NSRunningApplication(processIdentifier: pid_t($0)) }
        if homeApp?.isTerminated == true { homeApp = nil }
        if homeApp == nil, let bundleID = job.homeBundleID {
            homeApp = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first
        }

        // A walkthrough: back there and start it, no chat. An opened chat took focus from
        // that app, so the walkthrough thought the user had left and kept switching back.
        if entry.walkthrough != nil {
            backgroundJobs.remove(id)
            // Lavender from here to the first point ("taking you to Safari…"), never green.
            overlay.setTutoring(true)
            overlay.showWorking("taking you to \(homeApp?.localizedName ?? "where you asked")…")
            Task { @MainActor in
                await returnHome(job, homeApp: homeApp)
                then?()
            }
            return
        }

        if chat.isOpen {
            let oldHome = chat.homeApp
            let oldBundleID = chat.homeBundleID
            let oldPID = chat.homeProcessID
            let oldChat = chat.model.chat
            let oldMessages = chat.stash()
            let detached = coordinator.detachChatForCapsule()
            let oldConversation = detached?.conversation ?? Conversation()
            let firstQuestion = oldMessages.first(where: { $0.role == .user })?.text ?? "your chat"
            let answer = oldMessages.last(where: { $0.role == .assistant })?.text ?? ""
            var displaced = BackgroundJob(question: firstQuestion, kind: .answer,
                                          homeBundleID: oldBundleID ?? oldHome?.bundleIdentifier,
                                          homePID: oldPID ?? oldHome.map { Int32($0.processIdentifier) },
                                          conversation: oldConversation)
            displaced.complete(summary: "your chat about \(firstQuestion)", answer: answer, conversation: oldConversation)
            backgroundJobs.remove(id)
            if backgroundJobs.add(displaced, task: nil) {
                backgroundJobs.setChatMessages(oldMessages, as: oldChat, for: displaced.id)
                backgroundJobs.setSnipMemory(detached?.snipMemory, for: displaced.id)
            }
        } else {
            backgroundJobs.remove(id)
        }

        coordinator.restoreBackgroundConversation(job.conversation, snipMemory: entry.snipMemory)
        let snipArea = entry.snipMemory?.view?.markedOnScreen
        Task { @MainActor in
            // Back to where it was asked first; the chat opens there once the move is done
            // (it used to open at once, left behind on the desktop the user came from).
            await returnHome(job, homeApp: homeApp)
            let spot = chatSpot(snipArea: snipArea, homeApp: homeApp)
            chat.restore(messages, as: entry.lookupChat, logoAt: spot, homeApp: homeApp)
            Log.app.notice("Go there: chat opened \(snipArea != nil ? "by the snipped area" : "in its window", privacy: .public)")
            then?()
        }
    }

    /// Brings back the tab, window and desktop a job was asked in, and returns once the move
    /// is over. In Chrome or Safari the browser selects the exact tab, brings its window front
    /// and switches to its desktop (accessibility can't see windows on other desktops).
    /// Otherwise, or if the tab is gone: that window (un-minimised, raised), then its app.
    private func returnHome(_ job: BackgroundJob, homeApp: NSRunningApplication?) async {
        guard let homeApp else {
            Log.app.notice("Go there: its app has quit")
            return
        }
        await returnTo(homeApp, title: job.homeWindowTitle, frame: job.homeWindowFrame, tab: job.homeTab)
    }

    /// Back to an exact place: a browser's tab when known, else that app's window by title or
    /// frame, following it to its desktop. "Go there!" and a walkthrough's "Back" both use it.
    private func returnTo(_ homeApp: NSRunningApplication, title: String?, frame: Rect?, tab homeTab: BrowserTab?) async {
        let pid = homeApp.processIdentifier
        let spaceChange = SpaceChangeWatch()
        var found = false
        if let tab = homeTab {
            switch tab.browser {
            case .chrome: found = await WindowSwitcher.show(tab, in: homeApp)
            case .safari: found = (try? await AppleScriptRunner.run(tab.safariReturnScript, app: tab.browser.name)) == "true"
            }
            if found { Log.app.notice("Go there: its tab, by \(tab.browser.name, privacy: .public)") }
        }
        var returned = AXInspector.HomeReturn.byTab
        if !found {
            returned = AXInspector.raiseHomeWindow(pid: pid, title: title, frame: frame)
            AXInspector.bringToFront(pid: pid)
            homeApp.activate()
            Log.app.notice("Go there: \(homeTab != nil ? "the tab is gone; " : "", privacy: .public)\(returned.rawValue, privacy: .public)")
        }
        // In front, and the desktop switch (if any) over: the chat must open on the new one.
        for _ in 0..<20 where NSWorkspace.shared.frontmostApplication?.processIdentifier != pid {
            try? await Task.sleep(for: .milliseconds(50))
        }
        let switched = await spaceChange.wait(upTo: .milliseconds(700))
        if switched { try? await Task.sleep(for: .milliseconds(150)) }  // the slide settles
        // Its window was on another desktop (accessibility sees only this one's): now that the
        // app's desktop is showing, look again and raise that exact window.
        if returned == .none || returned == .byFrame {
            let again = AXInspector.raiseHomeWindow(pid: pid, title: title, frame: frame)
            if again != .none { Log.app.notice("Go there: on its desktop, \(again.rawValue, privacy: .public)") }
        }
        Log.app.notice("""
            Go there: app in front \(NSWorkspace.shared.frontmostApplication?.processIdentifier == pid, privacy: .public), \
            desktop switched \(switched, privacy: .public)
            """)
    }

    /// Where the chat comes back (AppKit): by the top-right of what was snipped, else inside
    /// the home window's top right (its focused window, now on this desktop), else at the
    /// companion.
    private func chatSpot(snipArea: Rect?, homeApp: NSRunningApplication?) -> CGPoint {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        if let area = snipArea {
            return CGPoint(x: area.maxX, y: primaryHeight - area.minY)
        }
        if let pid = homeApp?.processIdentifier, let frame = AXInspector.focusedWindowFrameOnScreen(pid: pid) {
            return CGPoint(x: frame.maxX - 40, y: primaryHeight - frame.minY - 90)
        }
        return overlay.companionTriangleCenter
    }

    /// ✕ or Escape on the chat bubble: close it and forget the conversation.
    private func closeChat() {
        keepInLookup()  // with a question still unanswered too
        coordinator.closeChat()
        overlay.endGuide()
        chat.close()
        // Closed in the notch: back to its main panel, the notch staying open.
        if chat.hostedInNotch {
            chat.hostedInNotch = false
            notch.model.tab = .home
        }
    }

    /// Asked out loud with ⌃⌥: the chat, whatever opened it, is a conversation in Lookup from now on (user's ask, 2027-01-02).
    private func keepIfSpoken() {
        if chat.model.chat == nil, coordinator.currentFlow?.spoken == true { chat.model.chat = UUID() }
    }

    /// A chat summoned with the double tap, or by asking out loud, is a conversation in Lookup too (user's ask, 2027-01-02).
    /// Not one that never showed: a few words the companion said itself.
    private func keepInLookup() {
        guard let id = chat.model.chat, !chat.isParked || notchChat.has(id) else { return }
        notchChat.take(chat.model.messages, as: id, skill: chat.model.skill?.name)
    }

    /// "Saved" / "Remembered" in the chat's header for a moment. (Was inside `#if DEBUG`, so
    /// Release builds didn't compile.)
    /// Remember (a line of the last answer) and Save (the chat as a file), only on the user's click.
    private func wireKeep(_ model: ChatModel) {
    model.onRemember = { [weak self, weak model] in
        guard let self, let model, let answer = model.messages.last(where: { $0.role == .assistant })?.text else { return }
        let prose = MessageFormat.segments(answer).compactMap { if case .text(let text) = $0 { text } else { nil } }.joined(separator: " ")
        let first = prose.split(separator: ".", maxSplits: 1).first.map(String.init) ?? prose
        guard let line = RememberPrompt.confirm(String(first.prefix(160))) else { return }
        let reply = MemoryStore.shared.reply(to: .remember(line))
        if reply.ok { Self.flashKept("Remembered", in: model) } else { RememberPrompt.tell(reply.message) }
    }
    model.onSaveAnswer = { [weak model] in
        guard let model else { return }
        let turns: [(role: SavedAnswer.Role, text: String)] = model.messages.compactMap { message in
            switch message.role {
            case .user: (.user, message.text)
            case .assistant: (.assistant, message.text)
            case .error: nil
            }
        }
        guard let file = AnswerArchive.save(turns) else { RememberPrompt.tell("Couldn't save this answer."); return }
        Self.flashKept("Saved", in: model)
        AnswerArchive.reveal(file)
    }
    }

    private static func flashKept(_ note: String, in model: ChatModel) {
        model.keptNote = note
        Task { @MainActor [weak model] in
            try? await Task.sleep(for: .seconds(1.6))
            model?.keptNote = nil
        }
    }

    #if DEBUG
    /// The background dock with no model (`CLICKBAIT_BENCH_DOCK=1`): three tiles (two
    /// working, one done) for 8 s, a running card streaming for 6 s, then three peels into the top slot, each sliding the
    /// others down. Logged "Bench: …" per phase for the main-thread sampler.

    #if DEBUG
    /// `CLICKBAIT_TEST_GUIDANCE` (=<folder> also renders it): a labelled highlight and an armed,
    /// pulsing arrow at one region; checks the arrow is primary and on top, the labels apart, a
    /// click outside does nothing, a click inside advances (and dismisses) only the armed guide,
    /// a resize moves the box, and dismissing the rest clears the overlay.
    private func runGuidanceTestIfRequested() {
        guard let value = ProcessInfo.processInfo.environment["CLICKBAIT_TEST_GUIDANCE"] else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            let screen = NSScreen.screens.first?.frame ?? .zero
            let region = CGRect(x: screen.midX - 150, y: screen.midY - 50, width: 300, height: 100)
            var advanced = 0
            let box = guidance.show(GuideRequest(kind: .highlight, target: .bounds(region), label: "Recent files", priority: 1))
            let arrow = guidance.show(GuideRequest(kind: .arrow, target: .point(CGPoint(x: region.midX, y: region.midY)),
                                                   label: "Click here", priority: 2, armed: true, pulse: true,
                                                   onArmedClick: { advanced += 1 }))
            let items = guidance.debugItems
            let primary = items.last.map { "\($0.kind)" } ?? "none"
            let labels = items.compactMap(\.labelFrame)
            let apart = labels.count == 2 && !labels[0].intersects(labels[1])
            if value != "1" {
                let renderer = ImageRenderer(content: guidance.debugOverlay.frame(width: screen.width, height: screen.height)
                    .background(Color(white: 0.92)))
                renderer.scale = 1
                if let image = renderer.nsImage, let tiff = image.tiffRepresentation,
                   let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                    try? png.write(to: URL(fileURLWithPath: value).appendingPathComponent("guidance.png"))
                }
            }
            guidance.clicked(at: CGPoint(x: 5, y: 5))
            let outside = advanced
            guidance.clicked(at: CGPoint(x: region.midX + 4, y: region.midY + 3))
            let inside = advanced, left = guidance.debugItems.count
            box.update(target: .bounds(region.insetBy(dx: -40, dy: -20)))
            let grown = guidance.debugItems.first?.box?.width ?? 0
            box.dismiss()
            arrow.dismiss()  // already gone: a no-op
            Log.app.notice("Guidance test: primary \(primary, privacy: .public), labels apart \(apart), outside click advanced \(outside), inside click advanced \(inside), guides left \(left), resized box \(grown) (was \(region.width + 12)), cleared \(self.guidance.debugItems.isEmpty)")
        }
    }
    #endif

    /// `CLICKBAIT_TEST_MENUS=1`: logs what Accessibility returns for each running app's menu
    /// bar (raw error codes), to tell a ClickBait bug from macOS not exposing menus.
    private func runMenuTestIfRequested() {
        guard ProcessInfo.processInfo.environment["CLICKBAIT_TEST_MENUS"] != nil else { return }
        Task.detached {
            try? await Task.sleep(for: .seconds(2))
            for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
                let element = AXUIElementCreateApplication(app.processIdentifier)
                var bar: CFTypeRef?
                let barError = AXUIElementCopyAttributeValue(element, kAXMenuBarAttribute as CFString, &bar)
                var names: [String] = []
                if barError == .success, let bar {
                    var children: CFTypeRef?
                    AXUIElementCopyAttributeValue(bar as! AXUIElement, kAXChildrenAttribute as CFString, &children)
                    for child in (children as? [AXUIElement] ?? []).prefix(8) {
                        var title: CFTypeRef?
                        AXUIElementCopyAttributeValue(child, kAXTitleAttribute as CFString, &title)
                        names.append(title as? String ?? "?")
                    }
                }
                let outline = AXInspector.menuOutline(frontmostPID: app.processIdentifier).count
                Log.app.notice("Menu test: \(app.localizedName ?? "?", privacy: .public) bar \(barError.rawValue, privacy: .public) items \(names.joined(separator: ","), privacy: .public) outline \(outline, privacy: .public) trusted \(AXIsProcessTrusted(), privacy: .public)")
            }
        }
    }

    /// `CLICKBAIT_TEST_GOTHERE=<Chrome pid>`: a done job whose home is a tab that isn't
    /// showing, in Chrome's back-most window with more than one tab; "go there!" on it; then
    /// checks the tab is focused and showing, and the chat opened on this desktop inside it.
    private func runGoThereTestIfRequested() {
        guard let value = ProcessInfo.processInfo.environment["CLICKBAIT_TEST_GOTHERE"], let pid = pid_t(value) else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            let target: BrowserTab? = await Task.detached { () -> BrowserTab? in
                guard let app = SBApplication(processIdentifier: pid), let windows = app.value(forKey: "windows") as? SBElementArray else { return nil }
                func value(_ object: SBObject, _ key: String) -> Any? {
                    let raw = object.value(forKey: key)
                    return (raw as? SBObject)?.get() ?? raw
                }
                for case let window as SBObject in windows.reversed() {
                    guard let tabs = window.value(forKey: "tabs") as? SBElementArray, tabs.count > 1,
                          let active = (value(window, "activeTabIndex") as? NSNumber)?.intValue else { continue }
                    let pick = active == 1 ? 2 : 1
                    guard let tab = tabs.object(at: pick - 1) as? SBObject,
                          let id = value(tab, "id").flatMap({ Int("\($0)") }) else { continue }
                    return BrowserTab(browser: .chrome, windowID: value(window, "id").flatMap { Int("\($0)") } ?? 0,
                                      tab: id, title: value(tab, "title") as? String ?? "", url: "")
                }
                return nil
            }.value
            guard let target else {
                Log.app.notice("GT: no window with a hidden tab")
                return
            }
            var job = BackgroundJob(question: "go there test", kind: .answer, homeBundleID: "com.google.Chrome",
                                    homePID: pid, conversation: Conversation())
            job.homeTab = target
            guard backgroundJobs.add(job, task: nil) else {
                Log.app.notice("GT: dock full")
                return
            }
            backgroundJobs.complete(job.id, answer: "Test answer.", conversation: Conversation())
            try? await Task.sleep(for: .seconds(0.5))
            goThere(job.id) {
                let focused = AXInspector.focusedWindowTitle(pid: pid)
                let window = AXInspector.focusedWindowFrameOnScreen(pid: pid)
                let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
                let placement = self.chat.debugPlacement
                let inside = placement.flatMap { chat -> Bool? in
                    guard let window else { return nil }
                    let top = primaryHeight - chat.frame.maxY  // the chat's top, in Quartz
                    return chat.frame.midX >= window.minX && chat.frame.midX <= window.maxX && top >= window.minY && top <= window.maxY
                }
                Log.app.notice("""
                    GT: front app pid \(NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0, privacy: .public); \
                    shows target \(HomeWindow.tabMatches(target.title, page: focused ?? ""), privacy: .public); \
                    chat on this desktop \(placement?.onThisDesktop ?? false, privacy: .public); \
                    chat inside its window \(inside.map { "\($0)" } ?? "unknown", privacy: .public)
                    """)
            }
        }
    }

    /// `CLICKBAIT_TEST_CARD_VOICE=1`: a done card's voice button records ~1.5 s, folding drops it,
    /// then voice pressed twice fast (no model: nothing is transcribed).
    private func runCardVoiceTestIfRequested() {
        guard ProcessInfo.processInfo.environment["CLICKBAIT_TEST_CARD_VOICE"] != nil else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(3))
            let done = BackgroundJob(question: "card voice test", kind: .answer, homeBundleID: nil, homePID: nil, conversation: Conversation())
            backgroundJobs.add(done, task: nil)
            backgroundJobs.complete(done.id, answer: "Test answer.", conversation: Conversation())
            try? await Task.sleep(for: .seconds(0.5))
            capsules.expand(done.id)
            try? await Task.sleep(for: .seconds(0.5))
            capsules.followUp(done.id, .tap(.voice))
            Log.app.notice("Test: after voice: \(self.capsules.followUpState(done.id), privacy: .public), recording \(self.coordinator.isCardRecording, privacy: .public)")
            try? await Task.sleep(for: .seconds(1.5))
            Log.app.notice("Test: 1.5 s on: \(self.capsules.followUpState(done.id), privacy: .public), recording \(self.coordinator.isCardRecording, privacy: .public)")
            capsules.followUp(done.id, .collapse)  // folding drops the recording, no model
            Log.app.notice("Test: after fold: \(self.capsules.followUpState(done.id), privacy: .public), recording \(self.coordinator.isCardRecording, privacy: .public)")
            capsules.followUp(done.id, .tap(.voice))
            capsules.followUp(done.id, .tap(.voice))  // pressed while the mic starts: gives up
            Log.app.notice("Test: rapid voice ×2: \(self.capsules.followUpState(done.id), privacy: .public), recording \(self.coordinator.isCardRecording, privacy: .public)")
        }
    }

    /// `CLICKBAIT_TEST_NOTCH_VOICE=1`: the notch Ask card's voice wiring end to end, as the
    /// card calls it (its start once read success as "isn't ready" and left the microphone on,
    /// 2026-10-24). Records ~1 s of the room each step; nothing is asked. Logs PASS or FAIL.
    private func runNotchVoiceTestIfRequested() {
        guard ProcessInfo.processInfo.environment["CLICKBAIT_TEST_NOTCH_VOICE"] != nil else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(4))  // the speech model loads
            var failures: [String] = []
            func check(_ ok: Bool, _ what: String) {
                if !ok { failures.append(what) }
                Log.app.notice("Notch voice test: \(ok ? "ok" : "FAILED", privacy: .public) \(what, privacy: .public)")
            }
            // 1. Start: success is nil, and the microphone is on.
            let reason = notchChat.model.voice.start()
            check(reason == nil && coordinator.isCardRecording, "start → recording (got \(reason ?? "nil"))")
            try? await Task.sleep(for: .seconds(1))
            // 2. Stop: a result, and the microphone is off.
            let result = await notchChat.model.voice.finish()
            if case .failure(let error) = result { check(false, "stop → \(error.message)") } else { check(true, "stop → heard") }
            check(!coordinator.isCardRecording, "stop → microphone off")
            // 3. Dictation takes the microphone from a recording.
            _ = notchChat.model.voice.start()
            let dictation = coordinator.startDictation()
            check(dictation == nil && !coordinator.isCardRecording, "dictation takes over (got \(dictation ?? "nil"))")
            _ = await coordinator.finishDictation(prompt: "", words: OwnWords(settings.ownWords))
            coordinator.endDictation()
            // 4. Esc stops a recording.
            _ = notchChat.model.voice.start()
            _ = overlay.onEscape?()
            check(!coordinator.isCardRecording, "Esc stops the recording")
            Log.app.notice("Notch voice test: \(failures.isEmpty ? "PASS" : "FAIL: " + failures.joined(separator: "; "), privacy: .public)")
        }
    }

    /// `CLICKBAIT_ROUTE_BENCH=1`: the local model sorts every labelled question (`RoutingCases`)
    /// as the shadow router does, with no screen; logs each miss and the accuracy. Asks the model
    /// ~50 short questions (a minute or two).
    private func runRouteBenchIfRequested() {
        guard ProcessInfo.processInfo.environment["CLICKBAIT_ROUTE_BENCH"] != nil else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(4))
            let provider = settings.makeProvider()
            let apps = Array(AppLocator.installed().keys)
            var right = 0
            let start = ContinuousClock.now
            for item in RoutingCases.all {
                var ask = AskRequest(question: item.question, screenshotJPEG: Data(), screenshotWidth: 0, screenshotHeight: 0,
                                     context: ScreenContext(appName: "Safari"))
                ask.routeIntent = true
                let reply = await AskCoordinator.reply(from: provider, to: ask, within: ProviderOperation.classifyRequest.timeout)
                let got = reply.flatMap { IntentRouter.parse($0, apps: apps) }?.intent
                if got == item.expected { right += 1 } else {
                    Log.app.notice("Route bench: miss \"\(item.question, privacy: .public)\": \(item.expected.rawValue, privacy: .public) → \(got?.rawValue ?? "no reply", privacy: .public)")
                }
            }
            Log.app.notice("Route bench: \(right, privacy: .public)/\(RoutingCases.all.count, privacy: .public) right in \(String(describing: ContinuousClock.now - start), privacy: .public)")
        }
    }

    private func runDockBenchmarkIfRequested() {
        guard ProcessInfo.processInfo.environment["CLICKBAIT_BENCH_DOCK"] != nil else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(3))
            func job(_ kind: BackgroundJob.Kind) -> BackgroundJob {
                BackgroundJob(question: "why does this crash on launch", kind: kind, homeBundleID: nil, homePID: nil,
                              conversation: Conversation())
            }
            Log.app.notice("Bench: dock")
            let done = job(.answer)
            backgroundJobs.add(done, task: nil)
            backgroundJobs.complete(done.id, answer: "It's nil until Settings load.", conversation: Conversation())
            backgroundJobs.add(job(.answer), task: nil)
            backgroundJobs.add(job(.snip), task: nil)
            try? await Task.sleep(for: .seconds(8))
            // The running card open while its answer streams, ~12 updates a second.
            Log.app.notice("Bench: card")
            if let working = backgroundJobs.entries.first(where: { $0.job.isWorking }) {
                capsules.expand(working.id)
                let words = "The error means the optional was nil when it was force-unwrapped on line 42. ".split(separator: " ")
                for index in 0..<72 {
                    if ProcessInfo.processInfo.environment["CLICKBAIT_BENCH_DOCK"] != "still" {
                        backgroundJobs.append("", speech: words[index % words.count] + " ", to: working.id)
                    }
                    try? await Task.sleep(for: .milliseconds(83))
                }
                capsules.fold(working.id)
            }
            // The done card with its suggestions (set here, so no model is asked).
            Log.app.notice("Bench: result")
            backgroundJobs.setSuggestions(["Show me the fixed code", "Why is it nil at launch?"], for: done.id)
            capsules.expand(done.id)
            try? await Task.sleep(for: .seconds(4))
            capsules.fold(done.id)
            Log.app.notice("Bench: peel")
            for _ in 0..<3 {
                if let last = backgroundJobs.entries.last { backgroundJobs.remove(last.id) }
                let next = job(.snip)
                backgroundJobs.add(next, task: nil)
                let index = backgroundJobs.entries.firstIndex(where: { $0.id == next.id })
                overlay.peel(tone: .capture)
                try? await Task.sleep(for: .seconds(2))
            }
            Log.app.notice("Bench: done")
            backgroundJobs.removeAll()
        }
    }

    /// Streams a canned answer into an open chat, ~12 updates a second as real answers come,
    /// with no model (`CLICKBAIT_BENCH_CHAT=1`): for the "Companion stalled" log and samples.
    private func runChatBenchmarkIfRequested() {
        guard ProcessInfo.processInfo.environment["CLICKBAIT_BENCH_CHAT"] != nil else { return }
        let answer = String(repeating: "The list of prices is **empty**, so `len(prices)` is 0 and Python can't divide by zero. ", count: 6)
            + "\n\n```python\ntotal = sum(prices) / len(prices) if prices else 0\n```\n\nThen run it again with an empty cart."
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(3))
            Log.app.notice("Bench: chat open")
            chat.open(logoAt: overlay.companionTriangleCenter)
            chat.model.addUser("why does this crash?")
            chat.model.isBusy = true
            try? await Task.sleep(for: .seconds(1))
            Log.app.notice("Bench: chat stream")
            // The companion points meanwhile, so a stall during streaming is logged.
            if let screen = NSScreen.main?.frame {
                overlay.guide(to: (0..<4).map { index in
                    let x = screen.midX + 300 * cos(Double(index) * .pi / 2), y = screen.midY + 200 * sin(Double(index) * .pi / 2)
                    return ScreenPointer(label: "part \(index + 1)", appKit: Point(x: x, y: y), quartz: Point(x: x, y: screen.maxY - y))
                })
            }
            var shown = 0
            while shown < answer.count {
                shown = min(answer.count, shown + 9)
                chat.model.setAssistant(String(answer.prefix(shown)))
                try? await Task.sleep(for: .milliseconds(83))
            }
            chat.model.isBusy = false
            try? await Task.sleep(for: .seconds(1))
            Log.app.notice("Bench: chat done")
        }
    }
    #endif
}

/// Whether the active desktop changes, from when it's made: "go there!" waits for the slide
/// before opening the chat, so it opens on the new desktop.
@MainActor
private final class SpaceChangeWatch {
    private var changed = false
    private var observer: NSObjectProtocol?

    init() {
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.changed = true }
        }
    }

    /// True if it changed by the end of `limit`.
    func wait(upTo limit: Duration) async -> Bool {
        let deadline = ContinuousClock.now + limit
        while !changed, ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(40)) }
        if let observer { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        observer = nil
        return changed
    }
}
