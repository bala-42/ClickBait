import AppKit
import ClickBaitCore
import OSLog
import SwiftUI

/// ⌘ held over an app in the Dock, or a folder or a file in the Dock, Finder or on the desktop: the companion flies over and turns
/// into see-through paper with its windows, its files or its content (user's asks, 2026-12-30). ⌘ can be let go then; it folds
/// back once the pointer is off both the thing and the paper.
@MainActor
final class Glance {
    static let shared = Glance()
    /// Set by the app delegate.
    weak var overlay: OverlayController?
    var enabled: () -> Bool = { false }

    private let model = GlanceModel()
    private var trigger = GlanceTrigger()
    private var monitors: [Any] = []
    private var ticker: Timer?
    private var panel: NSPanel?
    private var target: GlanceTarget?
    private var anchor = CGRect.zero, side = GlanceLayout.Side.above
    private var asking = false, asked = CGPoint(x: -1, y: -1)
    private var loading: Task<Void, Never>?, folding: Task<Void, Never>?
    private var rested = (at: CGPoint.zero, since: TimeInterval(0)), offSince: TimeInterval?
    /// The companion is the paper just now: whatever happens, `finish` brings it back.
    private var away = false

    var isOpen: Bool { model.isOpen }
    /// The file on Inventory's Shelf under the pointer (set by its tile): no one else need be asked.
    var shelved: URL?

    func start() {
        guard monitors.isEmpty else { return }
        model.changed = { [weak self] in self?.place(gliding: true) }
        model.fold = { [weak self] in self?.fold() }
        let mask: NSEvent.EventTypeMask = [.flagsChanged, .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel]
        if let other = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] event in MainActor.assumeIsolated { self?.saw(event) } }) { monitors.append(other) }
        // Deckhand's own windows in front: only the keys, the clicks may be on the paper.
        if let own = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown], handler: { [weak self] event in
            MainActor.assumeIsolated { self?.saw(event) }
            return event
        }) { monitors.append(own) }
    }

    /// ⌘ was for something else: ⌘⇥, which the monitors never see.
    func commandUsed() { trigger.used() }

    private func saw(_ event: NSEvent) {
        guard event.type == .flagsChanged else {
            trigger.used()
            if event.type != .scrollWheel { fold() }
            return
        }
        let flags = event.modifierFlags, others = !flags.isDisjoint(with: [.shift, .option, .control])
        trigger.modifiers(command: flags.contains(.command), others: others, at: Self.now)
        if others { fold() }
        guard trigger.isHeld, enabled(), ticker == nil else { return }
        rested = (NSEvent.mouseLocation, Self.now)
        asked = CGPoint(x: -1, y: -1)
        let ticker = Timer(timeInterval: 1 / 30, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        RunLoop.main.add(ticker, forMode: .common)
        self.ticker = ticker
    }

    private static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    /// Only while ⌘ is held or the paper is out.
    private func tick() {
        let mouse = NSEvent.mouseLocation, now = Self.now
        if !NSEvent.modifierFlags.contains(.command) { trigger.modifiers(command: false, others: false, at: now) }  // a release can go missing
        guard trigger.isHeld || isOpen || loading != nil else {
            ticker?.invalidate()
            ticker = nil
            return
        }
        if hypot(mouse.x - rested.at.x, mouse.y - rested.at.y) > 3 { rested = (mouse, now) }
        let paper = paperFrame, pressed = NSEvent.pressedMouseButtons != 0
        // Clicks land on the paper only; a file dragged out of it goes to whatever is under the pointer.
        if isOpen { panel?.ignoresMouseEvents = !paper.contains(mouse) }
        if overlay?.looksBusy == true { return fold() }
        guard !pressed else { return }
        if isOpen {
            if GlanceLayout.keeps(mouse, anchor: anchor, paper: paper) { offSince = nil } else if offSince == nil { offSince = now }
            if let offSince, now - offSince > 0.35 { return fold() }
            if paper.contains(mouse) { return }
        }
        // Not the same place twice, and one question at a time.
        guard !asking, loading == nil, hypot(mouse.x - asked.x, mouse.y - asked.y) > 3, trigger.isHeld else { return }
        guard trigger.looks(inFinder: false, isOpen: isOpen, rested: now - rested.since, at: now) else { return }
        let finderToo = trigger.looks(inFinder: true, isOpen: isOpen, rested: now - rested.since, at: now)
        if let shelved {
            asked = mouse
            if target != .file(shelved) { look(at: .file(shelved), anchor: CGRect(x: mouse.x - 30, y: mouse.y - 22, width: 60, height: 44), side: .beside) }
            return
        }
        let places = Self.asks(at: mouse).filter { $0.isDock || finderToo }
        guard !places.isEmpty else { return }
        (asking, asked) = (true, mouse)
        let primary = NSScreen.screens.first?.frame.height ?? 0, point = CGPoint(x: mouse.x, y: primary - mouse.y)
        Task {
            let found = await Task.detached(priority: .userInitiated) { () -> (target: GlanceTarget, frame: CGRect, isDock: Bool)? in
                for place in places { if let found = GlanceTarget.under(point, in: place.pid, isDock: place.isDock) { return (found.target, found.frame, place.isDock) } }
                return nil
            }.value
            asking = false
            // Over the edge before Finder's longer wait was up: Finder is asked next time.
            if found == nil, !finderToo { asked = CGPoint(x: -1, y: -1) }
            guard let found, trigger.isHeld, found.target != target else { return }
            var frame = CGRect(x: found.frame.minX, y: primary - found.frame.maxY, width: found.frame.width, height: found.frame.height)
            // A list's row runs across the whole window: the paper goes by the pointer.
            if !found.isDock, frame.width > 200 { frame = CGRect(x: mouse.x - 24, y: frame.minY, width: 48, height: frame.height) }
            look(at: found.target, anchor: frame, side: found.isDock ? Self.dockSide : .beside)
        }
    }

    /// Whom to ask about `mouse`: the Dock near its edge (it may be hidden, or magnified), then Finder where its window or the desktop is on top.
    private static func asks(at mouse: CGPoint) -> [(pid: pid_t, isDock: Bool)] {
        func pid(_ id: String) -> pid_t? { NSRunningApplication.runningApplications(withBundleIdentifier: id).first?.processIdentifier }
        guard AXIsProcessTrusted(), let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) else { return [] }
        let edge: CGFloat = switch dockSide {
        case .rightOf: mouse.x - screen.frame.minX
        case .leftOf: screen.frame.maxX - mouse.x
        default: mouse.y - screen.frame.minY
        }
        let dock = edge < 160 ? pid("com.apple.dock").map { [($0, true)] } ?? [] : []
        guard screen.visibleFrame.contains(mouse) else { return dock }  // on the Dock's own strip, or the menu bar
        let top = AXInspector.window(at: Point(x: mouse.x, y: (NSScreen.screens.first?.frame.height ?? 0) - mouse.y))
        guard let finder = pid("com.apple.finder"), top == nil || top?.pid == finder else { return dock }
        return dock + [(finder, false)]
    }

    private static var dockSide: GlanceLayout.Side {
        switch UserDefaults(suiteName: "com.apple.dock")?.string(forKey: "orientation") {
        case "left": .rightOf
        case "right": .leftOf
        default: .above
        }
    }

    private func look(at new: GlanceTarget, anchor: CGRect, side: GlanceLayout.Side) {
        guard let screen = NSScreen.screens.first(where: { $0.frame.intersects(anchor) }) else { return }
        target = new
        loading?.cancel()
        folding?.cancel()
        loading = Task {
            let content = await model.read(new, on: screen)
            guard !Task.isCancelled else { return }
            loading = nil
            // The pointer went elsewhere meanwhile.
            guard isOpen || GlanceLayout.keeps(NSEvent.mouseLocation, anchor: anchor, paper: .zero) else { return target = isOpen ? target : nil }
            (self.anchor, self.side, offSince) = (anchor, side, nil)
            await show(content, on: screen)
            Log.app.notice("Glance: \(self.model.kind, privacy: .public), \(self.shelved != nil ? "Shelf" : side == .beside ? "Finder" : "Dock", privacy: .public)")
        }
    }

    private func show(_ content: GlanceModel.Content, on screen: NSScreen) async {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        if isOpen, panel.frame == screen.frame {  // from one thing to the next: the same paper, changing
            withAnimation(Self.motion(Look.Motion.grow)) { model.set(content) }
            return place(gliding: true)
        }
        if isOpen { finish() }  // on another screen
        panel.setFrame(screen.frame, display: false)
        model.set(content)
        place(gliding: false)
        model.companion = local(overlay?.companionTriangleCenter ?? NSEvent.mouseLocation)
        panel.orderFrontRegardless()
        // Drawn once as the companion, so it grows out of it.
        try? await Task.sleep(for: .milliseconds(30))
        guard target != nil else { return finish() }
        away = true
        overlay?.setRingOpen(true)
        withAnimation(Self.motion(Look.Motion.grow)) { model.isOpen = true }
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: model.spoken, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
    }

    /// Back into the companion, where it belongs by the pointer now.
    func fold() {
        loading?.cancel()
        loading = nil
        target = nil
        offSince = nil
        guard isOpen else { return }
        panel?.ignoresMouseEvents = true
        let mouse = NSEvent.mouseLocation
        model.companion = local(CGPoint(x: mouse.x + 35, y: mouse.y - 25))
        let motion = Self.motion(Look.Motion.grow)
        withAnimation(motion) { model.isOpen = false }
        folding = Task {
            try? await Task.sleep(for: .milliseconds(motion == nil ? 0 : 460))  // until it has settled
            if !Task.isCancelled { finish() }
        }
    }

    private func finish() {
        panel?.orderOut(nil)
        model.isOpen = false
        guard away, let frame = panel?.frame else { return }
        away = false
        overlay?.setRingOpen(false, from: CGPoint(x: frame.minX + model.companion.x, y: frame.maxY - model.companion.y))
    }

    private static func motion(_ animation: Animation) -> Animation? { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : animation }

    /// A point on the screen, from the panel's top left corner.
    private func local(_ point: CGPoint) -> CGPoint {
        guard let frame = panel?.frame else { return .zero }
        return CGPoint(x: point.x - frame.minX, y: frame.maxY - point.y)
    }

    private var paperFrame: CGRect {
        guard isOpen, let frame = panel?.frame else { return .null }
        return CGRect(x: frame.minX + model.paper.minX, y: frame.maxY - model.paper.maxY, width: model.paper.width, height: model.paper.height)
    }

    private func place(gliding: Bool) {
        guard let frame = panel?.frame else { return }
        // Its width changes with the file: the list may slide, but not out from under the pointer.
        let old = paperFrame, mouse = NSEvent.mouseLocation, isOnList = gliding && model.pane != nil && old.contains(mouse)
        let place = GlanceLayout.place(model.size, widest: model.widest, at: anchor, side, list: isOnList ? GlanceModel.listWidth : nil, pointer: mouse.x, from: old, on: frame)
        withAnimation(gliding ? Self.motion(Look.Motion.reveal) : nil) {
            model.flipped = place.flipped
            model.paper = CGRect(origin: local(CGPoint(x: place.frame.minX, y: place.frame.maxY)), size: place.frame.size)
        }
    }

    /// Over the whole screen, so the paper glides inside it; `tick` lets clicks through everywhere else.
    private func makePanel() -> NSPanel {
        let panel = OverlayController.makePanel(frame: .zero)
        panel.animationBehavior = .none
        panel.level = WindowLayers.dock  // over the Dock, under a file being dragged
        let view = GlanceHost(rootView: GlanceStage(model: model))
        view.sizingOptions = []
        panel.contentView = view
        return panel
    }

    private final class GlanceHost: NSHostingView<GlanceStage> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
}

@MainActor @Observable
final class GlanceModel {
    enum Content {
        case windows(name: String, icon: NSImage?, note: String?)
        case folder(FolderLook)
        case file(FileLook)
    }
    /// `pad` goes round the paper and between its parts; a list's rows are closer, `between`. Icons sit in a `slot`, `inset` into their strip, so names line up under the title.
    static let pad: CGFloat = 10, between: CGFloat = 4, inset: CGFloat = 10, slot: CGFloat = 28, strip: CGFloat = 32, row: CGFloat = 40, listWidth: CGFloat = 292
    /// The title's strip, with its room above and below.
    static let header = strip + 2 * pad
    /// A file beside the list is as wide as its shape makes it, between these.
    static let paneWidths: ClosedRange<CGFloat> = 160...380
    static let title: CGFloat = 28
    /// A window's picture is this tall, with its title under it: as large as it was captured sharp (user's ask, 2026-12-30), smaller when there are many.
    var pictured: CGFloat { app.windows.count > 6 ? 150 : 225 }

    var isOpen = false
    var flipped = false
    private(set) var content: Content?
    /// Folders gone into, the first one last out.
    private(set) var trail: [FolderLook] = []
    private(set) var pane: FileLook?
    /// The folders gone into beside the list, by resting on them, the first one last out.
    private(set) var above: [FileLook] = []
    /// Its windows, when it's an app.
    let app: SwitcherModel
    var note: String?
    /// From the screen's top left corner.
    var paper = CGRect.zero
    var companion = CGPoint.zero
    @ObservationIgnored var changed: () -> Void = {}
    @ObservationIgnored var fold: () -> Void = {}
    @ObservationIgnored private var most = CGSize(width: 680, height: 480)
    @ObservationIgnored private var room: CGFloat = 1200
    @ObservationIgnored private var tallest: CGFloat = 860
    /// The newest file in the folder last read, so the paper opens at its width.
    @ObservationIgnored private var ready: FileLook?
    @ObservationIgnored private var resting: Task<Void, Never>?
    @ObservationIgnored private var entering: Task<Void, Never>?
    /// Where the pointer was when what's beside the list last changed under it.
    @ObservationIgnored private var landed: CGPoint?
    @ObservationIgnored var pointer: () -> CGPoint = { NSEvent.mouseLocation }
    @ObservationIgnored private var pictures: Task<Void, Never>?

    init(app: SwitcherModel = SwitcherModel()) { self.app = app }

    var kind: String {
        switch content {
        case .windows: "windows"
        case .folder: "folder"
        case .file: "file"
        case nil: "nothing"
        }
    }

    var spoken: String {
        switch content {
        case .windows(let name, _, let note): note ?? "\(name), \(app.windows.count) windows"
        case .folder(let look): look.problem ?? "\(look.url.lastPathComponent), \(look.total) items"
        case .file(let look): "\(look.url.lastPathComponent), \(look.about)"
        case nil: ""
        }
    }

    func read(_ target: GlanceTarget, on screen: NSScreen) async -> Content {
        most = CopyPreview.most(on: screen.frame)
        room = screen.visibleFrame.width - 48
        tallest = screen.visibleFrame.height - 48
        switch target {
        case .app(let url):
            let running = NSWorkspace.shared.runningApplications.first { $0.bundleURL?.standardizedFileURL.path == url.standardizedFileURL.path }
            let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: ""), icon = NSWorkspace.shared.icon(forFile: url.path)
            await app.load(of: running?.processIdentifier ?? -1, on: screen)
            // A blocked app's windows are never captured.
            if let running, !WindowPictures.shared.blocked(running.bundleIdentifier ?? "") {
                pictures?.cancel()
                pictures = Task { await app.loadThumbnails() }
            }
            let note: String? = running == nil ? "Not open" : !app.windows.isEmpty ? nil
                : CGPreflightScreenCaptureAccess() ? "No windows open" : "Allow Screen Recording in Settings to see its windows"
            return .windows(name: name, icon: icon, note: note)
        case .file(let url):
            if FolderLook.isFolder(url) || ArchiveTree.isArchiveName(url.lastPathComponent) {
                let look = await Task.detached(priority: .userInitiated) { await FolderLook.read(url) }.value
                ready = await Self.newest(in: look)
                return .folder(look)
            }
            return .file(await FileLook.read(url, most: most))
        }
    }

    func set(_ new: Content) {
        resting?.cancel()
        (content, trail, pane, above, note) = (new, [], nil, [], nil)
        if case .folder(let look) = new, let ready, ready.url == Self.newestFile(in: look) { pane = ready }
        ready = nil
    }

    /// As wide as the window's own shape makes it.
    func width(of window: SwitcherModel.Item) -> CGFloat {
        window.frame.height > 0 ? min(max((window.frame.width / window.frame.height * pictured).rounded(), pictured * 0.7), pictured * 2) : pictured * 1.6
    }

    /// The windows, row by row, as many to a row as fit.
    var rows: [[SwitcherModel.Item]] {
        let most = min(room, 1200)
        var rows: [[SwitcherModel.Item]] = [], wide: CGFloat = 0
        for window in app.windows {
            let width = width(of: window) + Self.pad
            if rows.isEmpty || wide + width > most { (rows, wide) = (rows + [[]], 0) }
            rows[rows.count - 1].append(window)
            wide += width
        }
        return rows
    }

    /// The paper's, worked out rather than measured, so it's placed before it's drawn.
    var size: CGSize {
        switch content {
        case .windows(_, _, let note):
            if let note { return CGSize(width: 260, height: Self.header + Self.tall(note, in: 260) + Self.pad) }
            let rows = rows, widest = rows.map { $0.reduce(0) { $0 + width(of: $1) + Self.pad } }.max() ?? 0
            return CGSize(width: max(widest + Self.pad, 176), height: min(Self.header + min(CGFloat(rows.count), 3.5) * (pictured + Self.title + Self.pad), tallest))
        case .folder:
            guard pane != nil else { return CGSize(width: Self.listWidth, height: listHeight) }
            return CGSize(width: Self.listWidth + paneSize.width + Self.pad, height: paneSize.height + 2 * Self.pad)
        case .file(let look): return CGSize(width: max(look.size.width, 208) + 2 * Self.pad, height: Self.header + look.size.height + Self.pad)
        case nil: return .zero
        }
    }

    /// What a folder says when it has no files to show.
    static func words(_ look: FolderLook) -> String? { look.problem ?? (look.rows.isEmpty ? "Nothing in here" : nil) }

    /// How tall a message is on a paper this wide.
    private static func tall(_ words: String, in width: CGFloat) -> CGFloat {
        ceil((words as NSString).boundingRect(with: CGSize(width: width - 2 * (pad + inset), height: 400), options: .usesLineFragmentOrigin, attributes: [.font: NSFont.systemFont(ofSize: 13)]).height)
    }

    /// Never shorter than the folders it was opened from: the paper would shrink from under the pointer, and close.
    var listHeight: CGFloat { if case .folder(let look) = content { Self.tallest(look, trail) } else { 0 } }
    private static func tallest(_ look: FolderLook, _ trail: [FolderLook]) -> CGFloat { ([look] + trail).map(listHeight).max() ?? 0 }
    private static func listHeight(_ look: FolderLook) -> CGFloat {
        Self.header + (Self.words(look).map { Self.tall($0, in: Self.listWidth) } ?? CGFloat(min(look.rows.count, 11)) * (Self.row + Self.between) - Self.between) + Self.pad
    }

    /// Only its width is the file's: another height would move the rows from under the pointer.
    var paneSize: CGSize { CGSize(width: min(max(pane?.size.width ?? 0, Self.paneWidths.lowerBound), Self.paneWidths.upperBound), height: Self.paneHeight(listHeight)) }
    var widest: CGFloat { if pane != nil { Self.listWidth + Self.paneWidths.upperBound + Self.pad } else { size.width } }
    private static func paneHeight(_ list: CGFloat) -> CGFloat { max(200, list - 2 * pad) }

    private static func newestFile(in look: FolderLook) -> URL? { (look.rows.first { !$0.isFolder && $0.url != nil } ?? look.rows.first { $0.url != nil })?.url }
    private static func newest(in look: FolderLook, from trail: [FolderLook] = []) async -> FileLook? {
        guard let url = newestFile(in: look) else { return nil }
        return await FileLook.read(url, most: CGSize(width: paneWidths.upperBound, height: paneHeight(tallest(look, trail))))
    }

    /// Resting on a file shows it beside the list; on a folder or a zip, what's in it (user's report, 2026-12-30: folders did nothing).
    func rest(on row: FolderLook.Row?) {
        resting?.cancel()
        guard let row, let url = row.url else { return }
        resting = Task {
            try? await Task.sleep(for: .milliseconds(90))  // not in passing
            guard !Task.isCancelled else { return }
            let look = await FileLook.read(url, most: CGSize(width: Self.paneWidths.upperBound, height: paneSize.height))
            guard !Task.isCancelled else { return }
            withAnimation(Look.Motion.reveal) { (pane, above) = (look, []) }
            landed = nil
            changed()
        }
    }

    /// Resting on a folder beside the list goes into it, and on the strip above its files (`row` nil) back out: no clicks (user's ask, 2026-12-31).
    func enter(_ row: FolderLook.Row?) {
        guard let from = pane, row != nil || !above.isEmpty else { return }
        afterRest { [self] in
            if let row {
                guard let url = row.url, !FolderLook.isAway(url) else { return }
                let look = await FileLook.read(url, most: CGSize(width: Self.paneWidths.upperBound, height: paneSize.height))
                guard !Task.isCancelled, pane?.url == from.url else { return }
                withAnimation(Look.Motion.reveal) { (pane, above) = (look, above + [from]) }
                landed = pointer()
            } else if pane?.url == from.url { up() }
        }
    }

    func up() {
        entering?.cancel()
        guard let last = above.last else { return }
        withAnimation(Look.Motion.reveal) { (pane, above) = (last, above.dropLast()) }
        landed = pointer()
    }

    func leave() { entering?.cancel() }

    /// What has just changed under a still pointer isn't being rested on: it would fall from folder to folder.
    private func afterRest(_ act: @escaping () async -> Void) {
        entering?.cancel()
        entering = Task {
            while let landed, hypot(pointer().x - landed.x, pointer().y - landed.y) < 4 {
                try? await Task.sleep(for: .milliseconds(40))
                if Task.isCancelled { return }
            }
            try? await Task.sleep(for: .milliseconds(350))
            if !Task.isCancelled { await act() }
        }
    }

    func open(_ row: FolderLook.Row) {
        guard let url = row.url else { return }
        guard row.isFolder else {
            fold()
            NSWorkspace.shared.open(url)
            return
        }
        guard case .folder(let here) = content else { return }
        go { ($0, self.trail + [here]) } to: { await FolderLook.read(url) }
    }

    func back() {
        guard let last = trail.last else { return }
        go { ($0, self.trail.dropLast()) } to: { last }
    }

    private func go(_ next: @escaping (FolderLook) -> (FolderLook, [FolderLook]), to read: @escaping @Sendable () async -> FolderLook) {
        resting?.cancel()
        resting = Task {
            let look = await Task.detached(priority: .userInitiated) { await read() }.value
            let (folder, trail) = next(look), first = await Self.newest(in: folder, from: trail)
            guard !Task.isCancelled else { return }
            withAnimation(Look.Motion.reveal) {
                (content, self.trail, pane, above) = (.folder(folder), trail, first, [])
            }
            changed()
        }
    }

    enum Act: String, CaseIterable { case minimise = "Minimise", fullScreen = "Full screen", close = "Close" }

    func act(_ act: Act, on window: SwitcherModel.Item) {
        guard let element = WindowSwitcher.element(of: window) else { return note = "On another desktop: click it first" }
        switch act {
        case .minimise: AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
        case .fullScreen:
            fold()
            WindowSwitcher.bringForward(window)
            AXUIElementSetAttributeValue(element, "AXFullScreen" as CFString, kCFBooleanTrue)
        case .close:
            var button: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, kAXCloseButtonAttribute as CFString, &button) == .success, let button else { return }
            AXUIElementPerformAction(button as! AXUIElement, kAXPressAction as CFString)  // an element, as asked: the app still asks to save
            Task {
                try? await Task.sleep(for: .milliseconds(500))
                guard WindowSwitcher.element(of: window) == nil else { return }
                withAnimation(Look.Motion.reveal) { app.drop(window.id) }
                if app.windows.isEmpty { fold() } else { changed() }
            }
        }
    }
}
