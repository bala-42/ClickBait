import AppKit
import ClickBaitCore

/// Walks the user through a multi-step how-to on their own screen: the lavender
/// companion points at each step's target with the instruction in its label, and the
/// screen is watched until the step is done — cheapest signals first:
/// - a click on the current target (every ¼ s),
/// - the app's own clickable elements (every ¾ s): the target appearing, a later step's
///   target appearing (the user went ahead), or the menu to open when the target is
///   inside a closed menu,
/// - a tiny screen sample (about once a second, only while the target can't be found)
///   to notice the screen changing,
/// - and only when a change can't be explained that way, the model looking at the
///   screen (at most every 6 s).
/// Screenshots stay in memory; nothing is kept. Esc, closing the chat, a new question
/// or a blocked app ends it.
@MainActor
final class TutorialController {
    /// The chat's reply, rewritten as steps tick off.
    var onChecklist: ((String) -> Void)?
    /// The steps under the notch (`StepTracker`); nil once it's over.
    var onSteps: ((StepTracker.Steps?) -> Void)?
    /// Finished (`message` for the user, nil when stopped by them).
    var onFinished: ((String?) -> Void)?
    var speak: ((String) -> Void)?
    /// Opens or switches to an app (green "opening Notes…" / "opened Notes"): true once
    /// it's in front. For steps in another app.
    var openApp: ((String) async -> Bool)?
    /// Whether a name is an installed app ("Notes").
    var isInstalledApp: (String) -> Bool = { _ in false }

    private(set) var isActive = false
    private let overlay: OverlayController
    private let capturer = ScreenCapturer()

    private var plan = TutorialPlan(intro: "", steps: [])
    private var goal = ""
    private var index = 0
    private var speakSteps = false
    private var provider: (any LLMProvider)?
    private var context = ScreenContext()
    private var blocklist = AppBlocklist.defaults
    private var ignoreClickBait = true
    private var loop: Task<Void, Never>?

    private var startedAt = Date()
    private var lastProgress = Date()
    private var pendingClick: (point: Point, at: Date)?
    /// What the companion points at now (Quartz), and whether it's a menu to open first
    /// rather than the step's own target.
    private var currentFrame: Rect?
    /// The role of what the companion points at (AXButton…), and of the last step clicked.
    private var currentRole: String?
    private var lastClicked: (target: String, role: String?)?
    private var pointingAtMenu = false
    private var targetMissingSince: Date?
    private var lastSample: [UInt8]?
    private var screenChangedAt: Date?
    private var lastModelCheck = Date.distantPast
    /// When the user last completed a step by clicking: if the next target doesn't show
    /// up right after, the click may have finished the task (a dialog closing).
    private var clickedStepAt: Date?
    private var loggedTarget: Int?
    private var checking = false
    private var menuPaths: [Int: [String]] = [:]
    /// Steps whose menu search already ran (found or not): it isn't repeated every tick.
    private var menuSearched = Set<Int>()
    /// The user clicked the menu the companion pointed at: it's open, so its items are
    /// looked up directly (toggled by another click on it, cleared by any other click).
    private var menuOpened = false
    /// The user clicked somewhere since this step began. The companion stays on a step
    /// until then: nothing else (a later target showing, the model's check) moves it on.
    private var clickedSinceStep = false
    /// The menu the user just opened by clicking a "Open the … menu" step: the next step's
    /// item is inside it, so point at the item rather than at the menu again.
    private var openedMenu: String?
    /// Steps whose app was switched to already: the user leaving it again isn't fought.
    private var switchedFor = Set<Int>()
    /// The page that was open when a typing step began: a different one means it's done.
    private var addressAtStep: (index: Int, address: String?)?
    /// When a shortcut step began, and the clipboard then: ⌘C is done when it changes,
    /// other shortcuts when the screen does. Keys themselves are never read.
    private var shortcutStart: (index: Int, at: Date, clipboard: Int)?
    /// The planned steps are all done: check the task is finished, or plan what's left.
    private var needsContinuation = false
    private var continuations = 0
    private static let maxContinuations = 2
    /// A target that vanishes briefly (a menu redrawing) keeps the pointer this long
    /// before the companion falls back to showing the instruction.
    private static let missingGrace: TimeInterval = 1.5

    private static let tick: Duration = .milliseconds(250)
    private static let maxDuration: TimeInterval = 300
    private static let maxIdle: TimeInterval = 90
    private static let modelCheckInterval: TimeInterval = 6

    init(overlay: OverlayController) {
        self.overlay = overlay
    }

    /// `continues`: plan more once the steps run out (off when the steps are the whole task).
    func start(_ plan: TutorialPlan, goal: String, provider: any LLMProvider, context: ScreenContext,
               blocklist: AppBlocklist, ignoreClickBait: Bool = true, speak speakSteps: Bool,
               continues: Bool = true) {
        stop(message: nil)
        self.plan = plan
        self.goal = goal
        self.provider = provider
        self.context = context
        self.blocklist = blocklist
        self.ignoreClickBait = ignoreClickBait
        self.speakSteps = speakSteps
        index = 0
        startedAt = Date()
        lastProgress = Date()
        pendingClick = nil
        currentFrame = nil
        targetMissingSince = nil
        (missedAt, toldMissed) = (nil, false)
        lastSample = nil
        screenChangedAt = nil
        menuPaths = [:]
        menuSearched = []
        menuOpened = false
        switchedFor = []
        titleChecked = [:]
        oppositeChecked = []
        needsContinuation = false
        continuations = continues ? 0 : Self.maxContinuations
        isActive = true
        overlay.setTutoring(true)
        Log.ask.notice("Tutorial started: \(plan.steps.count, privacy: .public) steps: \(plan.steps.map(\.target).joined(separator: " → "), privacy: .private)")
        tell()
        loop = Task { [weak self] in await self?.run() }
    }

    /// Esc, a closed chat, a new question: end now. `message` is shown when given.
    func stop(message: String?) {
        guard isActive else { return }
        isActive = false
        loop?.cancel()
        loop = nil
        overlay.setTutoring(false)
        onSteps?(nil)
        Log.ask.notice("Tutorial ended at step \(self.index + 1, privacy: .public) of \(self.plan.steps.count, privacy: .public)")
        onFinished?(message)
    }

    /// Every left click anywhere (global AppKit point).
    func noteClick(_ point: NSPoint) {
        guard isActive else { return }
        clickedSinceStep = true
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        pendingClick = (Point(x: point.x, y: primaryHeight - point.y), Date())
    }

    /// A click that missed what the companion points at. "Not quite" waits a moment (the click may have
    /// done the step another way) and never does the step for them (idea: Narayan's Clicky study).
    private var missedAt: Date?
    private var toldMissed = false
    static func showsMiss(_ missedAt: Date?, now: Date = Date()) -> Bool {
        missedAt.map { (0.8..<3.6).contains(now.timeIntervalSince($0)) } ?? false
    }

    private func tell() {
        onChecklist?(checklistText)
        tellSteps()
    }

    private func tellSteps() {
        guard isActive else { return }
        onSteps?(.init(titles: plan.steps.map(\.instruction), index: index, missed: toldMissed, target: currentFrame))
    }

    private var checklistText: String {
        let intro = plan.intro.isEmpty ? "" : plan.intro + "\n\n"
        return intro + plan.checklist(done: index)
    }

    private var instruction: String {
        var text = plan.steps[index].instruction.lowercased()
        while text.hasSuffix(".") { text.removeLast() }
        return toldMissed ? "not quite, " + text : text
    }

    // MARK: - Watching

    private func run() async {
        if speakSteps { speak?(plan.steps[0].instruction) }
        var tick = 0
        while isActive, !Task.isCancelled {
            await check(tick: tick)
            tick += 1
            try? await Task.sleep(for: Self.tick)
        }
    }

    private func check(tick: Int) async {
        guard isActive else { return }
        if Date().timeIntervalSince(startedAt) > Self.maxDuration || Date().timeIntervalSince(lastProgress) > Self.maxIdle {
            stop(message: "I stopped the tutorial. Ask again any time.")
            return
        }
        let front = NSWorkspace.shared.frontmostApplication
        if blocklist.isBlocked(bundleID: front?.bundleIdentifier) {
            stop(message: "Tutorial stopped: Deckhand doesn't look at \(front?.localizedName ?? "that app").")
            return
        }

        if Self.showsMiss(missedAt) != toldMissed {
            toldMissed.toggle()
            tellSteps()
        }

        // A click on what the companion points at: the step is done (or the menu that
        // hides it is now open). Checked after a moment, once the click has landed.
        var refreshNow = false
        if let click = pendingClick, Date().timeIntervalSince(click.at) >= 0.35 {
            pendingClick = nil
            if let frame = currentFrame, Self.contains(frame, click.point, margin: 10), !pointingAtMenu,
               plan.steps[index].typing == nil {  // clicking into a field isn't typing in it
                advance(to: index + 1, reason: "clicked")
                return
            }
            if let frame = currentFrame, pointingAtMenu, Self.contains(frame, click.point, margin: 10) {
                menuOpened.toggle()
            } else {
                menuOpened = false
            }
            if let frame = currentFrame {
                let dx = max(frame.minX - click.point.x, 0, click.point.x - frame.maxX)
                let dy = max(frame.minY - click.point.y, 0, click.point.y - frame.maxY)
                if max(dx, dy) > 10 { missedAt = click.at }
                Log.ask.notice("""
                    Tutorial: click \(Int((dx * dx + dy * dy).squareRoot()), privacy: .public) pt from the target\(self.pointingAtMenu ? " (a menu to open)" : "", privacy: .public) \
                    — click \(Int(click.point.x), privacy: .public),\(Int(click.point.y), privacy: .public), target \
                    \(Int(frame.x), privacy: .public),\(Int(frame.y), privacy: .public) \(Int(frame.width), privacy: .public)×\(Int(frame.height), privacy: .public)
                    """)
            }
            refreshNow = true  // something else was clicked (a menu opened?): look again now
        }

        if needsContinuation {
            await continueOrFinish()
            return
        }

        // This step happens in another app: switch there (green), once per step — unless
        // the step just clicked opens that app ("System Settings…"): give it time to come.
        let opening = index > 0 && plan.steps[index].app.map { plan.steps[index - 1].opensApp($0) } == true
            && Date().timeIntervalSince(lastProgress) < 4
        // ClickBait's own window in front (its chat, its checklist): wait. Looking there for the
        // step's button found nothing, so the companion never went out to point.
        if front?.processIdentifier == ProcessInfo.processInfo.processIdentifier { return }
        if let wanted = plan.steps[index].app, !Self.isApp(wanted, front), isInstalledApp(wanted), !opening,
           switchedFor.insert(index).inserted, let openApp {
            await switchApp(to: wanted, using: openApp)
            return
        }

        // Keep a recent screen sample at all times, so a change (a dialog closing) shows
        // up the moment it happens rather than after a fresh baseline.
        if tick % 4 == 0, !overlay.isGuideFlying { await sampleScreen() }

        // A shortcut to press (⌘C, ⌘V): nothing to point at; the instruction by the cursor.
        let step = plan.steps[index]
        if step.isShortcut {
            if shortcutStart?.index != index {
                shortcutStart = (index, Date(), NSPasteboard.general.changeCount)
                currentFrame = nil
                overlay.tutorialHint(instruction)
            }
            guard let start = shortcutStart else { return }
            let pressed = step.copiesToClipboard
                ? NSPasteboard.general.changeCount != start.clipboard
                : screenChangedAt.map { $0.timeIntervalSince(start.at) > 1.2 } ?? false
            if pressed { advance(to: index + 1, reason: "shortcut") }
            return
        }

        guard refreshNow || tick % 2 == 0 else { return }
        let pid = front?.processIdentifier
        // A typing step in a browser is done once the page changes (to the typed site).
        if plan.steps[index].typing != nil {
            let page = await Task.detached(priority: .userInitiated) { () -> String? in
                var trace = ""
                return AXInspector.pageAddress(frontmostPID: pid, trace: &trace)?.address
            }.value
            guard isActive else { return }
            if addressAtStep?.index != index { addressAtStep = (index, page) }
            if let page, Self.typingDone(plan.steps[index], page: page, before: addressAtStep?.address) {
                advance(to: index + 1, reason: "typed")
                return
            }
        }
        let display = Self.displayUnderMouse()
        let elements = await Task.detached(priority: .userInitiated) {
            AXInspector.visibleElements(frontmostPID: pid, display: display)
        }.value
        guard isActive else { return }

        // A choice in a pop-up button: the choice itself once the pop-up is open, else the pop-up.
        if step.inPopUp == true {
            await pointInPopUp(step, elements: elements)
            return
        }

        // Typing a web address: the address bar, found by its shape.
        if step.typedHost != nil, let bar = await Task.detached(priority: .userInitiated, operation: {
            AXInspector.addressBarFrame(frontmostPID: pid)
        }).value {
            if loggedTarget != index {
                loggedTarget = index
                Log.ask.notice("Tutorial: step \(self.index + 1, privacy: .public) points at the address bar")
            }
            point(at: bar, label: instruction, menu: false)
            return
        }
        // A near-exact visible match wins; a looser one ("History" button for "Clear
        // History…") only if the target isn't an item in the app's menus.
        var visible = StepMatcher.find(step.target, in: elements, minimum: 0.95)
        // A menu's own title ("History", "File", "Safari"): from the menu bar, exactly. Never a
        // loose match: "Safari" found "Safari ▸ Hide Safari" (test drive, 2026-10-24).
        if visible == nil, await isMenuTitle(step.target, pid: pid) {
            let target = step.target
            if let title = await Task.detached(priority: .userInitiated, operation: { AXInspector.menuBarItemFrame(target, pid: pid) }).value {
                if loggedTarget != index {
                    loggedTarget = index
                    Log.ask.notice("Tutorial: step \(self.index + 1, privacy: .public) points at a menu title, from the menu bar")
                }
                point(at: title, label: instruction, menu: false)
                await checkForCompletion()
                return
            }
            // The menu bar won't say where: read it off the screen (below), never a loose item.
            if let frame = await fallbackFrame(for: step.target) {
                point(at: frame, label: instruction, menu: false)
                await checkForCompletion()
                return
            }
        }
        // Loose still means nearly the same name ("Night Shift" for "Night Shift…"); a
        // different thing that merely shares a word is never pointed at in its place.
        let isTitle = await isMenuTitle(step.target, pid: pid)
        if visible == nil, !isTitle, let loose = StepMatcher.find(step.target, in: elements, minimum: 0.85) {
            if menuSearched.insert(index).inserted, let path = await Task.detached(priority: .userInitiated, operation: {
                AXInspector.menuPath(to: step.target, frontmostPID: pid)
            }).value, !alreadyChosen(path) {
                menuPaths[index] = path
            }
            if menuPaths[index] == nil { visible = loose }
        }
        if let target = visible {
            if loggedTarget != index {
                loggedTarget = index
                Log.ask.notice("Tutorial: step \(self.index + 1, privacy: .public) points at a \(target.kind, privacy: .public)")
            }
            point(at: target.frame, label: instruction, menu: false)
            currentRole = target.role
            await checkForCompletion()
            return
        }
        // The user may have gone ahead (a later step's target is showing) — only in the app
        // that step belongs to: Finder's own search field once "skipped" System Settings.
        for later in (index + 1)..<min(index + 3, plan.steps.count)
        where clickedSinceStep
            && plan.steps[later].app.map({ Self.isApp($0, front) }) ?? true
            && StepMatcher.find(plan.steps[later].target, in: elements, minimum: 0.9) != nil {
            advance(to: later, reason: "went ahead")
            return
        }
        // Inside a closed menu? Point at the menu to open first.
        if !isTitle, menuSearched.insert(index).inserted, let path = await Task.detached(priority: .userInitiated, operation: {
            AXInspector.menuPath(to: step.target, frontmostPID: pid)
        }).value, !alreadyChosen(path) {
            menuPaths[index] = path
            Log.ask.notice("Tutorial: step \(self.index + 1, privacy: .public) is inside a menu (\(path.count - 1, privacy: .public) to open): \(path.joined(separator: " ▸ "), privacy: .public)")
            // Opening that menu becomes a step of the plan, so the pill and the chat's
            // checklist list the same steps (the pill used to say "open view first" on its own).
            if insertMenuSteps(path) { return }
        }
        // The menu holding it is open (the user just clicked it): point at the item.
        if menuOpened || menuPaths[index]?.first == openedMenu, let path = menuPaths[index], let frame = await openMenuItem(path, pid: pid) {
            if loggedTarget != index {
                loggedTarget = index
                Log.ask.notice("Tutorial: step \(self.index + 1, privacy: .public) points at an item in the open menu: \(path.joined(separator: " ▸ "), privacy: .public) at \(Int(frame.x), privacy: .public),\(Int(frame.y), privacy: .public) \(Int(frame.width), privacy: .public)×\(Int(frame.height), privacy: .public)")
            }
            point(at: frame, label: instruction, menu: false)
            return
        }
        if let path = menuPaths[index] {
            let opening = path.dropLast().reversed().compactMap { title in
                StepMatcher.find(title, in: elements).map { (title, $0) }
            }.first
            if let (title, element) = opening {
                // The step's own words, plus where it is: never a label the chat doesn't show.
                point(at: element.frame, label: "\(instruction) — in the \(title.lowercased()) menu", menu: true)
                await checkForCompletion()
                return
            }
        }

        // Nothing Accessibility shows: the menu bar's right side (Control Center, the clock), the
        // Apple menu, then the words on screen (the menus of an app that won't share them).
        if let frame = await fallbackFrame(for: step.target) {
            if loggedTarget != index {
                loggedTarget = index
                Log.ask.notice("Tutorial: step \(self.index + 1, privacy: .public) points at it by the menu bar or the screen's text")
            }
            point(at: frame, label: instruction, menu: false)
            await checkForCompletion()
            return
        }

        // "Show Path Bar" isn't there but "Hide Path Bar" is: it's already done. Say so and finish,
        // rather than "can't see it" (test drive, 2026-10-24).
        if let other = TutorialPlan.opposite(of: TutorialPlan.withoutEllipsis(step.target)), oppositeChecked.insert(step.target).inserted {
            let inMenus = await Task.detached(priority: .userInitiated) { AXInspector.menuPath(to: other, frontmostPID: pid) }.value?.last
                .map { TutorialPlan.withoutEllipsis($0).caseInsensitiveCompare(other) == .orderedSame } == true
            let present = StepMatcher.find(other, in: elements, minimum: 0.95) != nil || inMenus
            if present {
                Log.ask.notice("Tutorial: step \(self.index + 1, privacy: .public) is already done (its other side is showing)")
                overlay.tutorialHint("already done ✓")
                try? await Task.sleep(for: .seconds(1.2))
                finish()
                return
            }
        }

        // Nowhere to point. Give it a moment (menus redraw, windows animate) before
        // the companion leaves the last spot to show the instruction instead.
        if targetMissingSince == nil { targetMissingSince = Date() }
        if let since = targetMissingSince, Date().timeIntervalSince(since) >= Self.missingGrace {
            if let frame = currentFrame {
                // Stay where it was (lists come back incomplete while a menu is open);
                // flying home and back out looked jumpy. The label shows what to do.
                point(at: frame, label: instruction, menu: pointingAtMenu, keepMissing: true)
            } else {
                // Never had a target this step: say so, rather than point at something else.
                let place = menuPaths[index].flatMap(\.first).map { " — look in the \($0.lowercased()) menu" } ?? ""
                overlay.tutorialHint(place.isEmpty ? "can't see it yet: \(instruction)" : instruction + place)
            }
        }
        guard let since = targetMissingSince, !checking else { return }
        // It's in a known menu: nothing for the model to work out (its 5 s checks froze the
        // pointer while the user opened History three times). Keep pointing at the menu.
        guard menuPaths[index] == nil else { return }
        let missingFor = Date().timeIntervalSince(since)
        // Right after a step's click and the next target nowhere: maybe that click
        // finished the task. Ask at once instead of waiting.
        if let clicked = clickedStepAt, Date().timeIntervalSince(clicked) < 4, missingFor > 1.2 {
            clickedStepAt = nil
            await askModel()
            return
        }
        if missingFor > 2, Date().timeIntervalSince(lastModelCheck) > Self.modelCheckInterval,
           screenChangedAt.map({ Date().timeIntervalSince($0) < 10 }) ?? false || missingFor > 8 {
            await askModel()
        }
    }

    /// "Last Hour" in the "Clear" pop-up: opening it doesn't finish the step, choosing does.
    private func pointInPopUp(_ step: TutorialStep, elements: [ScreenElement]) async {
        var item = StepMatcher.find(step.target, in: elements.filter { $0.role == "AXMenuItem" }, minimum: 0.85)?.frame
        if item == nil, menuOpened { item = await fallbackFrame(for: step.target) }  // open, but Accessibility doesn't list it
        guard isActive else { return }
        let popUps = elements.filter { $0.role == "AXPopUpButton" }
        if item == nil, !menuOpened, StepMatcher.find(step.target, in: popUps, minimum: 0.85) != nil {
            advance(to: index + 1, reason: "already set")
            return
        }
        guard let frame = item ?? popUps.first?.frame else {
            if targetMissingSince == nil { targetMissingSince = Date() }
            if let since = targetMissingSince, Date().timeIntervalSince(since) >= Self.missingGrace { overlay.tutorialHint(instruction) }
            return
        }
        if loggedTarget != index {
            loggedTarget = index
            Log.ask.notice("Tutorial: step \(self.index + 1, privacy: .public) is in a pop-up (\(popUps.count, privacy: .public) in the window)")
        }
        point(at: frame, label: item == nil ? "open this, then choose \(step.target.lowercased())" : "choose \(step.target.lowercased())", menu: item == nil)
    }

    private func point(at frame: Rect, label: String, menu: Bool, keepMissing: Bool = false) {
        let moved = frame != currentFrame
        if moved { currentRole = nil }  // set again by the caller when known
        currentFrame = frame
        if moved { tellSteps() }
        pointingAtMenu = menu
        if !keepMissing { targetMissingSince = nil }
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let center = Point(x: frame.x + frame.width / 2, y: frame.y + frame.height / 2)
        // A wide thing (a menu item, a row, a button): the tip stops beside it, never over its words.
        let beside = frame.width > 2.5 * frame.height && frame.width < 900 && frame.y > 40
        overlay.tutorialPoint(at: ScreenPointer(label: label, appKit: Point(x: center.x, y: primaryHeight - center.y), quartz: center,
                                                outline: beside ? PartOutline(width: frame.width, height: frame.height) : nil))
    }

    /// A menu item an earlier step already chose isn't where this step is (a dialog's
    /// "Clear History" button isn't Safari ▸ Clear History… again): logged, and not used.
    private func alreadyChosen(_ path: [String]) -> Bool {
        guard plan.choseEarlier(path, before: index) else { return false }
        Log.ask.notice("Tutorial: step \(self.index + 1, privacy: .public)'s target is also \(path.joined(separator: " ▸ "), privacy: .public), chosen earlier; not going back there")
        return true
    }

    /// Puts "Open the View menu" (and any submenu) into the plan before the current step,
    /// unless the step before already opens it. False when nothing was added.
    private func insertMenuSteps(_ path: [String]) -> Bool {
        let previous = index > 0 ? TutorialPlan.withoutEllipsis(plan.steps[index - 1].target).lowercased() : nil
        let openers = path.dropLast().filter { TutorialPlan.withoutEllipsis($0).lowercased() != previous }
        guard !openers.isEmpty, openers.count == path.count - 1, plan.steps.count + openers.count <= TutorialPlan.maxSteps else {
            return false
        }
        let app = plan.steps[index].app
        let steps = openers.enumerated().map { offset, title in
            TutorialStep(target: title, instruction: offset == 0 ? "Open the \(title) menu" : "Open \(title)", app: app)
        }
        plan.steps.insert(contentsOf: steps, at: index)
        // Everything kept per step moves along with its step.
        menuPaths = Dictionary(uniqueKeysWithValues: menuPaths.map { ($0.key >= index ? $0.key + steps.count : $0.key, $0.value) })
        menuSearched = Set(menuSearched.map { $0 >= index ? $0 + steps.count : $0 })
        loggedTarget = nil
        Log.ask.notice("Tutorial: added \(steps.count, privacy: .public) menu step(s) before step \(self.index + steps.count + 1, privacy: .public)")
        tell()
        if speakSteps { speak?(plan.steps[index].instruction) }
        return true
    }

    private func advance(to next: Int, reason: String) {
        guard isActive, next > index || next < index else { return }
        lastClicked = reason == "clicked" && index < plan.steps.count ? (plan.steps[index].target, currentRole) : nil
        openedMenu = reason == "clicked" && index < plan.steps.count ? plan.steps[index].target : nil
        index = min(next, plan.steps.count)
        clickedSinceStep = false
        (missedAt, toldMissed) = (nil, false)
        lastProgress = Date()
        currentFrame = nil
        pointingAtMenu = false
        menuOpened = false
        targetMissingSince = nil
        Log.ask.notice("Tutorial: step \(self.index + 1, privacy: .public) of \(self.plan.steps.count, privacy: .public) (\(reason, privacy: .public))")
        clickedStepAt = reason == "clicked" ? Date() : nil
        tell()
        if index >= plan.steps.count {
            needsContinuation = true  // check it's really done; plan the rest if not
        } else if speakSteps {
            speak?(plan.steps[index].instruction)
        }
    }

    /// Choosing `target` is all that was asked: nothing of the request is left over ("the last hour"
    /// after Show All History was, and it said "done": user's report, 2026-12-26).
    private func isWholeTask(_ target: String) -> Bool {
        let app = plan.steps.last?.app ?? ""
        return MacGuide.plan(for: goal, app: app)?.steps.last?.target == target
            || MacGuide.leftOver(goal, beyond: plan.steps.map(\.target) + [app, "menu"]).isEmpty
    }

    /// All planned steps are done. The model's plans are often short ("click Share" for
    /// a longer task), so look at the screen: finished → done; otherwise plan the next
    /// steps from here and carry on (a couple of times at most).
    private func continueOrFinish() async {
        needsContinuation = false
        guard continuations < Self.maxContinuations, plan.steps.count < TutorialPlan.maxSteps, let provider else {
            finish()
            return
        }
        // The last step was a menu item without "…": by macOS convention it acts at once
        // ("Show All History"), so the task is done — no 5 s "anything left?" call. Items
        // with "…" open a dialog that still needs a click, so those are checked.
        let lastIndex = plan.steps.count - 1
        if let clicked = lastClicked, lastIndex >= 0,
           clicked.role == "AXMenuItem" || menuPaths[lastIndex] != nil,
           !clicked.target.hasSuffix("…"), !clicked.target.hasSuffix("..."), isWholeTask(clicked.target) {
            Log.ask.notice("Tutorial: the last step was a menu item that acts at once; finished")
            finish()
            return
        }
        // "Clear History…" opens a dialog whose button says "Clear History" (Empty Bin…, Force
        // Quit…): that's the last click. Found by Accessibility, no model call.
        if let clicked = lastClicked, clicked.target.hasSuffix("…") || clicked.target.hasSuffix("..."),
           let button = await dialogButton(named: TutorialPlan.withoutEllipsis(clicked.target)) {
            Log.ask.notice("Tutorial: the dialog's own button is the last step; no model")
            plan.steps.append(TutorialStep(target: button, instruction: "Click \(button)", app: plan.steps.last?.app))
            continuations = Self.maxContinuations  // that button finishes it
            tell()
            return
        }
        // The companion stays where it is while ClickBait looks (no flying back and forth).
        if let frame = currentFrame {
            point(at: frame, label: "checking…", menu: pointingAtMenu)
        } else {
            overlay.tutorialHint("checking…")
        }
        try? await Task.sleep(for: .milliseconds(600))  // let the last click take effect
        guard isActive else { return }
        // The last step was a dialog's button and the dialog is gone: finished, no need to
        // ask (a menu item as the last step usually opens a dialog: the model plans on).
        if let clicked = lastClicked, clicked.role == "AXButton" {
            let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier
            let display = Self.displayUnderMouse()
            let now = await Task.detached(priority: .userInitiated) {
                AXInspector.visibleElements(frontmostPID: pid, display: display)
            }.value
            guard isActive else { return }
            if !now.isEmpty, StepMatcher.find(clicked.target, in: now, minimum: 0.95) == nil {
                Log.ask.notice("Tutorial: the last step's button and its dialog are gone; finished")
                finish()
                return
            }
        }
        guard let capture = try? await capturer.captureDisplayUnderCursor(excluding: blocklist, ignoreClickBait: ignoreClickBait),
              let encoded = try? await ScreenshotEncoder.encodeInBackground(capture.image) else { finish(); return }
        guard isActive else { return }
        // One call: the planner answers "no steps" when the task is already finished.

        let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let display = Self.displayUnderMouse()
        let elements = await Task.detached(priority: .userInitiated) {
            AXInspector.visibleElements(frontmostPID: pid, display: display)
        }.value
        let geometry = capture.geometry(imageWidth: encoded.width, imageHeight: encoded.height)
        let done = plan.steps.map { step in step.app.map { "\(step.instruction) (in \($0))" } ?? step.instruction }
            .joined(separator: "; ")
        let here = NSWorkspace.shared.frontmostApplication?.localizedName
        let question = """
            \(goal)
            Already done: \(done).
            Now in \(here ?? "the app on screen"). What are the remaining clicks, in this app or others? \
            If it's finished, reply with no steps.
            """
        var next = AskRequest(question: question, screenshotJPEG: encoded.jpeg, screenshotWidth: encoded.width,
                              screenshotHeight: encoded.height, context: context,
                              elements: PromptElement.list(elements, geometry: geometry, question: goal, limit: 25))
        next.planTutorial = true
        next.browser = AppLocator.defaultBrowserName()
        let menus = await Task.detached(priority: .userInitiated) { AXInspector.menuOutline(frontmostPID: pid) }.value
        next.menuOutline = MenuOutline.relevant(menus, to: goal, limit: 25)
        // From text when Accessibility describes the screen (~1 s), else the screenshot.
        var reply: String?
        if TutorialPlanning.canUseTextOnly(elements: next.elements.count, menuItems: menus.count) {
            var textOnly = next
            textOnly.screenshotJPEG = Data()
            reply = await Self.reply(from: provider, to: textOnly, within: .seconds(15))
        }
        if reply == nil, isActive { reply = await Self.reply(from: provider, to: next, within: .seconds(25)) }
        guard isActive else { return }  // stopped meanwhile: stay stopped
        guard let reply, let more = TutorialPlan.parse(reply)?.expandingMenus(using: menus)
            .separatingSetup(frontmostApp: here, isInstalledApp: isInstalledApp), !more.steps.isEmpty else {
            finish()
            return
        }
        guard let rest = TutorialPlan.remaining(more, after: plan.steps) else {
            Log.ask.notice("Tutorial: the follow-up plan starts over; treating the task as done")
            finish()
            return
        }
        continuations += 1
        let room = TutorialPlan.maxSteps - plan.steps.count
        plan.steps += rest.prefix(room)
        lastProgress = Date()
        menuSearched = []
        Log.ask.notice("Tutorial: planned \(min(rest.count, room), privacy: .public) more step(s)")
        tell()
        if speakSteps { speak?(plan.steps[index].instruction) }
    }

    /// Still lavender (a walkthrough is never green): open the step's app, then plan this app's part from
    /// what's really there (the steps were guesses made in another app).
    private func switchApp(to app: String, using openApp: (String) async -> Bool) async {
        let segmentEnd = plan.steps[index...].firstIndex { $0.app?.lowercased() != app.lowercased() } ?? plan.steps.count
        Log.ask.notice("Tutorial: step \(self.index + 1, privacy: .public) is in another app; switching")
        currentFrame = nil
        let opened = await openApp(app)
        guard isActive else { return }
        guard opened else {
            stop(message: "I couldn't open \(app), so I stopped the tutorial.")
            return
        }
        try? await Task.sleep(for: .milliseconds(700))  // "opened Notes" stays a moment
        guard isActive else { return }
        overlay.clearAction()
        overlay.setTutoring(true)
        lastProgress = Date()
        menuSearched = []
        menuPaths = [:]
        guard index > 0, let provider else { return }  // the first app's steps were planned there
        overlay.tutorialHint("checking…")
        let part = plan.steps[index..<segmentEnd].map(\.instruction).joined(separator: "; ")
        let done = plan.steps[..<index].map(\.instruction).joined(separator: "; ")
        let question = "\(goal)\nAlready done: \(done).\nNow in \(app): the clicks here for this part: \(part)."
        guard let fresh = await planHere(question, provider: provider)?
            .separatingSetup(frontmostApp: app, isInstalledApp: isInstalledApp),
              isActive else { return }
        let here = fresh.steps.filter { $0.app == nil || $0.app?.lowercased() == app.lowercased() }
        guard !here.isEmpty else { return }
        let room = TutorialPlan.maxSteps - (plan.steps.count - (segmentEnd - index))
        plan.steps.replaceSubrange(index..<segmentEnd, with: here.prefix(max(room, 1)))
        Log.ask.notice("Tutorial: planned \(min(here.count, max(room, 1)), privacy: .public) step(s) in the new app")
        tell()
    }

    /// Plans from the frontmost app's menus and elements (text only, ~1–2 s).
    private func planHere(_ question: String, provider: any LLMProvider) async -> TutorialPlan? {
        let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let display = Self.displayUnderMouse()
        let elements = await Task.detached(priority: .userInitiated) {
            AXInspector.visibleElements(frontmostPID: pid, display: display)
        }.value
        let menus = await Task.detached(priority: .userInitiated) { AXInspector.menuOutline(frontmostPID: pid) }.value
        // No screenshot: the element list is given in points (an "image" the display's size).
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        let appKit = screen?.frame ?? .zero
        let geometry = ScreenGeometry(imageWidth: Int(appKit.width), imageHeight: Int(appKit.height),
                                      displayFrame: Rect(x: appKit.minX, y: appKit.minY, width: appKit.width, height: appKit.height),
                                      primaryDisplayHeight: Double(NSScreen.screens.first?.frame.height ?? appKit.height))
        var request = AskRequest(question: question, screenshotJPEG: Data(), screenshotWidth: Int(display.width),
                                 screenshotHeight: Int(display.height), context: ScreenContext(appName: NSWorkspace.shared.frontmostApplication?.localizedName),
                                 elements: PromptElement.list(elements, geometry: geometry, question: goal, limit: 25))
        request.planTutorial = true
        request.browser = AppLocator.defaultBrowserName()
        request.menuOutline = MenuOutline.relevant(menus, to: goal + " " + question, limit: 25)
        guard let reply = await Self.reply(from: provider, to: request, within: .seconds(15)) else { return nil }
        return TutorialPlan.parse(reply)?.expandingMenus(using: menus)
    }

    /// The typed site is open (youtube.com → www.youtube.com/…), or for search text, any
    /// new page has opened.
    private static func typingDone(_ step: TutorialStep, page: String, before: String?) -> Bool {
        guard let host = URL(string: page)?.host?.lowercased() else { return false }
        if let typed = step.typedHost { return host == typed || host.hasSuffix("." + typed) }
        return before != nil && page != before
    }

    private static func isApp(_ name: String, _ app: NSRunningApplication?) -> Bool {
        // Or the name it's installed under: VS Code runs as "Code".
        [app?.localizedName, app?.bundleURL?.deletingPathExtension().lastPathComponent].contains { $0?.caseInsensitiveCompare(name) == .orderedSame }
    }

    /// What `onFinished` reports when the task is done (checked by the app delegate).
    static let finishedMessage = "✓ Done!"

    private func finish() {
        guard isActive else { return }  // stopped by the user: never "finish" afterwards
        index = plan.steps.count
        currentFrame = nil
        tellSteps()
        isActive = false
        loop?.cancel()
        loop = nil
        overlay.tutorialDone(OverlayModel.walkthroughDone)
        if speakSteps { speak?("Done!") }
        Log.ask.notice("Tutorial finished")
        onFinished?(Self.finishedMessage)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard let self, !isActive else { return }
            overlay.setTutoring(false)
            onSteps?(nil)
        }
    }

    // MARK: - Screen and model

    /// A tiny grey copy of the screen compared with the last one: did anything change?
    /// A button named `name` in what's on screen now (the dialog a "…" item opened), waiting a
    /// moment for the dialog to appear.
    private func dialogButton(named name: String) async -> String? {
        for _ in 0..<4 {
            try? await Task.sleep(for: .milliseconds(250))
            guard isActive else { return nil }
            let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier
            let display = Self.displayUnderMouse()
            let elements = await Task.detached(priority: .userInitiated) {
                AXInspector.visibleElements(frontmostPID: pid, display: display)
            }.value
            if let button = elements.first(where: {
                $0.role == "AXButton" && ImpliedPointer.normalized($0.label) == ImpliedPointer.normalized(name)
            }) { return button.label }
        }
        return nil
    }

    /// The companion is flying, or the user clicked a moment ago (menus open, the companion
    /// sets off): no model call now. Gemma runs on the graphics chip that draws the screen,
    /// and checks then made the flight hitch (80–190 ms, 2026-10-24).
    private var busyOnScreen: Bool {
        overlay.isGuideFlying || clickedStepAt.map { Date().timeIntervalSince($0) < 1.2 } ?? false
    }

    /// Targets whose toggle's other side was looked for (once each, per walkthrough).
    private var oppositeChecked: Set<String> = []
    /// Whether each target is a menu title of the app in front (per walkthrough).
    private var titleChecked: [String: Bool] = [:]

    private func isMenuTitle(_ target: String, pid: pid_t?) async -> Bool {
        if let known = titleChecked[target] { return known }
        let name = TutorialPlan.withoutEllipsis(target)
        let title = await Task.detached(priority: .userInitiated) {
            MenuMemory.outline(pid: pid).contains { $0.lowercased().hasPrefix(name.lowercased() + " ▸ ") }
        }.value
        titleChecked[target] = title
        return title
    }

    /// An item in the open menu, checked against its menu's title: it must be on the same
    /// display, just below it. On a second display it was reported 949 pt off (your log,
    /// 2026-10-24); then it's read off the screen under the title instead.
    private func openMenuItem(_ path: [String], pid: pid_t?) async -> Rect? {
        let reported = await Task.detached(priority: .userInitiated) { AXInspector.openMenuItemFrame(path, frontmostPID: pid) }.value
        let first = path[0]
        guard let title = await Task.detached(priority: .userInitiated, operation: { AXInspector.menuBarItemFrame(first, pid: pid) }).value else {
            return reported
        }
        if let reported, reported.y >= title.y, reported.y - title.maxY < 900, reported.x > title.x - 60, reported.x < title.x + 600 {
            return reported
        }
        let below = Rect(x: title.x - 20, y: title.maxY, width: 560, height: 900)
        guard let capture = try? await capturer.captureDisplayUnderCursor(excluding: blocklist, at: Self.appKitPoint(title),
                                                                          ignoreClickBait: ignoreClickBait) else { return reported }
        let read = await ScreenText.find(path[path.count - 1], in: below, of: capture)
        let why = reported == nil ? "not given by Accessibility" : "reported away from its menu"
        Log.ask.notice("Tutorial: the open menu's item was \(why, privacy: .public); \(read != nil ? "found it on screen" : "not found on screen", privacy: .public)")
        return read ?? reported
    }

    /// A Quartz point as AppKit's (y up from the primary display's bottom).
    private static func appKitPoint(_ rect: Rect) -> NSPoint {
        let primary = NSScreen.screens.first?.frame.height ?? 0
        return NSPoint(x: rect.x + rect.width / 2, y: primary - (rect.y + rect.height / 2))
    }

    /// When the screen was last read for this step, and what it found.
    private var screenTextTried: (index: Int, at: Date, frame: Rect?)?

    private func fallbackFrame(for target: String) async -> Rect? {
        let extras = await Task.detached(priority: .userInitiated) { AXInspector.menuExtras() }.value
        if TutorialPlan.withoutEllipsis(target).caseInsensitiveCompare("Clock") == .orderedSame, let clock = extras.last {
            return clock.frame  // the date and time: the right-most status item
        }
        if let item = StepMatcher.find(target, in: extras, minimum: 0.85) { return item.frame }
        let display = Self.displayUnderMouse()
        if target.caseInsensitiveCompare("Apple") == .orderedSame {
            return Rect(x: display.minX + 6, y: display.minY + 3, width: 32, height: 28)  // the  at the far left
        }
        // Reading the screen takes a moment: at most every 1.5 s per step, the answer kept between.
        if let tried = screenTextTried, tried.index == index, Date().timeIntervalSince(tried.at) < 1.5 { return tried.frame }
        // The display the app's window is on (its menu bar is there), not the pointer's.
        let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let window = await Task.detached(priority: .userInitiated) { pid.flatMap { AXInspector.focusedWindowFrameOnScreen(pid: $0) } }.value
        var frame: Rect?
        if let capture = try? await capturer.captureDisplayUnderCursor(excluding: blocklist, at: window.map(Self.appKitPoint),
                                                                      ignoreClickBait: ignoreClickBait) {
            let shown = capture.displayFrame
            let primary = NSScreen.screens.first?.frame.height ?? shown.height
            let region = Rect(x: shown.minX, y: primary - shown.maxY, width: shown.width, height: shown.height)
            frame = await ScreenText.find(target, in: region, of: capture)
            if frame == nil { Log.ask.notice("Tutorial: \"\(target, privacy: .private)\" not found by reading the screen either") }
        }
        screenTextTried = (index, Date(), frame)
        return frame
    }

    #if DEBUG
    /// For the test driver: which step it's on, of how many, and what it points at now.
    var debugStep: (index: Int, count: Int, target: Rect?, label: String?) {
        (index, plan.steps.count, currentFrame, index < plan.steps.count ? plan.steps[index].target : nil)
    }
    #endif

    private func sampleScreen() async {
        guard let capture = try? await capturer.captureDisplayUnderCursor(excluding: blocklist, width: 128,
                                                                           ignoreClickBait: ignoreClickBait) else { return }
        let width = 32, height = 20
        var pixels = [UInt8](repeating: 0, count: width * height)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.draw(capture.image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return }
        if let last = lastSample {
            let difference = zip(pixels, last).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) } / pixels.count
            if difference > 4 { screenChangedAt = Date() }
        }
        lastSample = pixels
    }

    /// The task can be finished without ClickBait seeing the step's click (the user went
    /// their own way, or the plan was off). When the screen has changed since the last
    /// step and nothing has happened for a few seconds, ask whether it's done.
    private func checkForCompletion() async {
        guard !checking, let changed = screenChangedAt, changed > lastProgress,
              Date().timeIntervalSince(lastProgress) > 5,
              Date().timeIntervalSince(lastModelCheck) > Self.modelCheckInterval else { return }
        await askModel()
    }

    /// The model looks at the screen: which step is next, or is it done?
    private func askModel() async {
        guard let provider, !busyOnScreen else { return }
        checking = true
        lastModelCheck = Date()
        defer { checking = false }
        guard let capture = try? await capturer.captureDisplayUnderCursor(excluding: blocklist, ignoreClickBait: ignoreClickBait),
              let encoded = try? await ScreenshotEncoder.encodeInBackground(capture.image), isActive else { return }
        var request = AskRequest(question: goal, screenshotJPEG: encoded.jpeg, screenshotWidth: encoded.width,
                                 screenshotHeight: encoded.height, context: context)
        request.tutorialCheck = (plan, index + 1)
        let start = ContinuousClock.now
        guard let reply = await Self.reply(from: provider, to: request, within: .seconds(15)),
              let progress = TutorialProgress.parse(reply), isActive else { return }
        Log.ask.notice("Tutorial check: next step \(progress.nextStep, privacy: .public), done \(progress.done, privacy: .public) (\(String(describing: ContinuousClock.now - start), privacy: .public))")
        // Only after a click: the companion waits on its step until the user acts.
        guard clickedSinceStep else { return }
        if progress.done {
            advance(to: plan.steps.count, reason: "model: done")
        } else if (1...plan.steps.count).contains(progress.nextStep), progress.nextStep - 1 > index {
            // Only ever forward: a screenshot can't tell an undone step from one whose
            // effect isn't visible, and going back confused users.
            advance(to: progress.nextStep - 1, reason: "model")
        }
    }

    private nonisolated static func reply(from provider: any LLMProvider, to request: AskRequest, within limit: Duration) async -> String? {
        await withTaskGroup(of: String?.self) { group in
            group.addTask {
                var text = ""
                do { for try await chunk in provider.stream(request) { text += chunk } } catch { return nil }
                return text
            }
            group.addTask {
                try? await Task.sleep(for: limit)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    private static func contains(_ frame: Rect, _ point: Point, margin: Double) -> Bool {
        point.x >= frame.minX - margin && point.x <= frame.maxX + margin && point.y >= frame.minY - margin && point.y <= frame.maxY + margin
    }

    private static func displayUnderMouse() -> Rect {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        let frame = screen?.frame ?? .zero
        let primaryHeight = NSScreen.screens.first?.frame.height ?? frame.height
        return Rect(x: frame.minX, y: primaryHeight - frame.maxY, width: frame.width, height: frame.height)
    }
}
