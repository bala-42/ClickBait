import AppKit
import ClickBaitCore
import SwiftUI

/// ⌃⇧: the launcher opens out of the companion (user's ask, 2026-12-31; `LauncherRing` has its geometry). Held, it opens what the
/// pointer is on when the keys are let go; tapped, or let go in the middle, it stays for a click, or the arrows and Return.
@MainActor
final class LauncherController {
    @MainActor @Observable
    final class Model {
        /// Paths, web addresses and folders' ids, clockwise after Deckhand's own segment.
        var items: [String] = [] { didSet { if items != oldValue { save() } } }
        /// The user's own folders, each a ring of its own (user's ask, 2026-12-31, after Arc). One deep: a folder holds no folder.
        struct Folder: Codable, Equatable {
            var name = "folder", items: [String] = []
            /// The icon picked for it (`LauncherIcons`); nil for small ones of what's inside.
            var symbol: String?
        }
        var folders: [String: Folder] = [:] { didSet { if folders != oldValue { save() } } }
        /// The folder whose ring is out; nil for the first ring.
        var inside: String?
        var shown: [String] { inside.map { folders[$0]?.items ?? [] } ?? items }
        var target: Int?
        var open = false
        /// The companion's: from upright, clockwise, never the long way round.
        var angle = CompanionTriangle.restingAngle
        var origin = CGSize.zero
        var running: Set<String> = []
        /// Open on its own, without the keys held.
        var stays = false
        @ObservationIgnored fileprivate var save: () -> Void = {}
        var count: Int { shown.count + 1 }
        /// Of the largest ring, so going into a folder never runs off the screen.
        var most: Int { max(items.count, folders.values.map(\.items.count).max() ?? 0) + 1 }

        func aim(_ new: Int?) {
            guard new != target else { return }
            target = new
            if let new { angle = LauncherRing.turn(from: angle, to: LauncherRing.degrees(new, of: count)) }
        }
        /// Deckhand's own opens what's in the ring; in a folder the same place goes back.
        func name(_ index: Int) -> String {
            guard index > 0, shown.indices.contains(index - 1) else { return inside == nil ? "customise" : "back" }
            return name(of: shown[index - 1])
        }
        /// "Safari", "Downloads", "github.com".
        func name(of item: String) -> String {
            if let folder = folders[item] { return folder.name.isEmpty ? "folder" : folder.name }
            if Self.isWeb(item) { return (URL(string: item)?.host() ?? item).replacingOccurrences(of: "www.", with: "") }
            return FileManager.default.displayName(atPath: item).replacingOccurrences(of: ".app", with: "")
        }
    }

    let model = Model()
    private let overlay: OverlayController
    var enabled: () -> Bool = { true }
    private var panel: RingPanel?
    private var editor: NSPanel?
    private var waiting: Task<Void, Never>?, following: Timer?, elsewhere: Any?
    private static let side = 2 * (LauncherRing.farthest + 40)
    private static let key = "launcherItems", foldersKey = "launcherFolders"

    init(overlay: OverlayController, defaults: UserDefaults = .standard) {
        self.overlay = overlay
        model.items = defaults.stringArray(forKey: Self.key) ?? Self.dock()
        model.folders = defaults.data(forKey: Self.foldersKey).flatMap { try? JSONDecoder().decode([String: Model.Folder].self, from: $0) } ?? [:]
        model.save = { [weak model] in
            guard let model else { return }
            defaults.set(model.items, forKey: Self.key)
            defaults.set(try? JSONEncoder().encode(model.folders), forKey: Self.foldersKey)
        }
    }

    /// To start with: the first apps in the user's Dock.
    private static func dock() -> [String] {
        let tiles = UserDefaults(suiteName: "com.apple.dock")?.array(forKey: "persistent-apps") as? [[String: Any]] ?? []
        let apps = tiles.compactMap { (($0["tile-data"] as? [String: Any])?["file-data"] as? [String: Any])?["_CFURLString"] as? String }
            .compactMap { URL(string: $0)?.path(percentEncoded: false) }.map { $0.hasSuffix("/") ? String($0.dropLast()) : $0 }
        return LauncherRing.adding(apps.filter { FileManager.default.fileExists(atPath: $0) }.prefix(7) + [], to: [])
    }

    func handle(_ event: ChordDetector.Event) {
        switch event {
        case .launchPressed:
            if model.open { return close() }
            guard enabled(), !overlay.looksBusy, !CleaningMode.shared.on else { return }
            waiting = Task { [weak self] in
                try? await Task.sleep(for: .seconds(LauncherRing.hold))
                guard !Task.isCancelled, let self else { return }
                waiting = nil
                await show()
            }
        case .launchReleased:
            if waiting != nil {  // a tap
                stopWaiting()
                Task { await show(); stay() }
            } else if model.open, !model.stays {
                switch spot { case .segment(let index): choose(index); case .middle: stay(); case .outside: close() }
            }
        case .launchCancelled:
            stopWaiting()
            if !model.stays { close() }
        default: break
        }
    }

    private func stopWaiting() { waiting?.cancel(); waiting = nil }

    // MARK: Showing

    private func show() async {
        let pointer = NSEvent.mouseLocation
        guard !model.open, let screen = NSScreen.screens.first(where: { NSMouseInRect(pointer, $0.frame, false) })?.visibleFrame else { return }
        let middle = LauncherRing.place(x: pointer.x, y: pointer.y, of: model.most, on: Rect(x: screen.minX, y: screen.minY, width: screen.width, height: screen.height))
        let panel = self.panel ?? makePanel()
        self.panel = panel
        model.stays = false
        let companion = overlay.companionTriangleCenter
        (model.target, model.angle, model.inside, rested) = (nil, CompanionTriangle.restingAngle, nil, nil)
        model.origin = CGSize(width: companion.x - middle.x, height: middle.y - companion.y)
        model.running = Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleURL?.path(percentEncoded: false) }.map { $0.hasSuffix("/") ? String($0.dropLast()) : $0 })
        panel.setFrameOrigin(CGPoint(x: middle.x - Self.side / 2, y: middle.y - Self.side / 2))
        panel.orderFrontRegardless()
        model.open = true  // before the wait: let go meanwhile, it still counts
        overlay.setRingOpen(true)
        SoundCues.play(.rise)
        let timer = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.follow() } }
        RunLoop.main.add(timer, forMode: .common)
        following = timer
        elsewhere = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated {
                Log.app.notice("Launcher: a click elsewhere")
                self?.close()
            }
        }
        Log.app.notice("Launcher: open with \(self.model.items.count, privacy: .public)")
    }

    private func stay() {
        guard model.open else { return }
        model.stays = true
        panel?.makeKeyAndOrderFront(nil)  // for the arrows, Return and Esc
    }

    func close() {
        guard model.open else { return }
        (model.open, model.target, model.origin) = (false, nil, .zero)
        following?.invalidate()
        following = nil
        if let elsewhere { NSEvent.removeMonitor(elsewhere) }
        elsewhere = nil
        Log.app.notice("Launcher: closed")
        overlay.setRingOpen(false, from: panel.map { CGPoint(x: $0.frame.midX, y: $0.frame.midY) })
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(NotchPanel.foldTime))
            if let self, !model.open { panel?.orderOut(nil) }
        }
    }

    private var spot: LauncherRing.Spot {
        guard let frame = panel?.frame else { return .outside }
        let pointer = NSEvent.mouseLocation
        return LauncherRing.spot(x: pointer.x - frame.midX, y: pointer.y - frame.midY, of: model.count)
    }

    private var pointed = CGPoint.zero
    /// The folder (or, in one, the way back) the pointer came onto, and when.
    private var rested: (index: Int, since: TimeInterval)?
    private func follow() {
        let pointer = NSEvent.mouseLocation
        guard pointer != pointed else {  // still: the arrows have it
            // With the keys held there's no click: resting on a folder goes into it.
            if !model.stays, let rested, ProcessInfo.processInfo.systemUptime - rested.since > LauncherRing.rest { go(rested.index) }
            return
        }
        pointed = pointer
        let index: Int? = if case .segment(let index) = spot { index } else { nil }
        if index != model.target {
            if index != nil { SoundCues.play(.touch) }
            rested = index.flatMap { leads($0) ? ($0, ProcessInfo.processInfo.systemUptime) : nil }
        }
        model.aim(index)
    }

    /// Whether a segment leads to another ring.
    private func leads(_ index: Int) -> Bool {
        index == 0 ? model.inside != nil : model.shown.indices.contains(index - 1) && model.folders[model.shown[index - 1]] != nil
    }

    /// Into a folder, or back out. What's under the pointer then isn't rested on until it has left it and come back.
    private func go(_ index: Int) {
        let next = index == 0 ? nil : model.shown[index - 1]
        rested = nil
        SoundCues.play(.rise)
        withAnimation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : Look.Motion.open) { (model.inside, model.target) = (next, nil) }
        if case .segment(let under) = spot { model.aim(under) }
    }

    private func pressed(_ key: UInt16) -> Bool {
        switch key {
        case 53: if model.inside != nil { go(0) } else { close() }
        case 124, 125: step(1)
        case 123, 126: step(-1)
        case 36, 76: model.target.map(choose)
        case let key where Self.digits.contains(key):
            guard let index = Self.digits.firstIndex(of: key), index < model.shown.count else { return true }
            choose(index + 1)
        default: return false
        }
        return true
    }
    /// 1 to 9 on the top row: the segments clockwise after Deckhand's.
    private static let digits: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28, 25]
    private func step(_ by: Int) {
        model.aim(model.target.map { ($0 + by + model.count) % model.count } ?? (by > 0 ? 0 : model.count - 1))
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: model.name(model.target ?? 0)])
    }

    private func choose(_ index: Int) {
        if leads(index) {
            go(index)
            return stay()
        }
        let item = model.shown.indices.contains(index - 1) ? model.shown[index - 1] : nil
        close()
        SoundCues.play(.pop)
        guard index > 0 else { return customise() }
        guard let item else { return }
        if Model.isWeb(item) { return _ = URL(string: item).map(NSWorkspace.shared.open) }
        let url = URL(filePath: item)
        guard FileManager.default.fileExists(atPath: url.path) else {
            return overlay.showJobResult("couldn't find \(model.name(of: item))", tone: .error, force: true)
        }
        if url.pathExtension == "app" {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
        } else {
            NSWorkspace.shared.open(url)
        }
    }

    private func makePanel() -> RingPanel {
        let panel = RingPanel(contentRect: CGRect(x: 0, y: 0, width: Self.side, height: Self.side), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        Self.dress(panel)
        panel.level = WindowLayers.dropRing
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.contentView = NSHostingView(rootView: LauncherView(model: model))
        panel.onClick = { [weak self] in
            guard let self else { return }
            if case .segment(let index) = spot { choose(index) } else { close() }
        }
        panel.onAway = { [weak self] in if self?.model.stays == true { self?.close() } }
        panel.onKey = { [weak self] in self?.pressed($0) ?? false }
        return panel
    }

    private static func dress(_ panel: NSPanel) {
        (panel.isOpaque, panel.backgroundColor, panel.hasShadow) = (false, .clear, false)
        panel.ignoresMouseEvents = false  // said outright, or clicks fall through a clear window (`PadController.makePanel`)
        panel.sharingType = .none
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
    }

    private final class RingPanel: NSPanel {
        var onClick: () -> Void = {}
        var onKey: (UInt16) -> Bool = { _ in false }
        var onAway: () -> Void = {}
        override func resignKey() {
            super.resignKey()
            onAway()
        }
        override var canBecomeKey: Bool { true }
        override func sendEvent(_ event: NSEvent) {
            switch event.type {
            case .leftMouseDown, .rightMouseDown: onClick()
            case .leftMouseUp, .rightMouseUp: break
            case .keyDown where onKey(event.keyCode): break
            default: super.sendEvent(event)
            }
        }
    }

    // MARK: What's in it

    private final class EditorPanel: NSPanel {
        override var canBecomeKey: Bool { true }
        override func cancelOperation(_ sender: Any?) { orderOut(nil) }
        /// Back from another app, the first click counts: macOS gives it only to the window that has the keyboard.
        override func sendEvent(_ event: NSEvent) {
            if event.type == .leftMouseDown, !isKeyWindow, attachedSheet == nil { makeKey() }
            super.sendEvent(event)
        }
    }

    /// Deckhand's own segment: the apps in the ring, their order, and more of them.
    func customise() {
        let panel = editor ?? {
            let panel = EditorPanel(contentRect: CGRect(origin: .zero, size: LauncherEditor.size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            Self.dress(panel)
            panel.hasShadow = true
            panel.level = .floating
            panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            panel.contentView = NSHostingView(rootView: LauncherEditor(model: model, files: { [weak self] in self?.pick(for: $0) }, close: { [weak panel] in panel?.orderOut(nil) }))
            return panel
        }()
        editor = panel
        let pointer = NSEvent.mouseLocation
        if let room = NSScreen.screens.first(where: { NSMouseInRect(pointer, $0.frame, false) })?.visibleFrame {
            panel.setFrameOrigin(CGPoint(x: min(max(pointer.x - LauncherEditor.size.width / 2, room.minX + 12), room.maxX - LauncherEditor.size.width - 12),
                                         y: min(max(pointer.y - LauncherEditor.size.height / 2, room.minY + 12), room.maxY - LauncherEditor.size.height - 12)))
        }
        panel.makeKeyAndOrderFront(nil)
    }

    /// Files and folders, in a sheet of the list's own. Run by itself the chooser opened behind the app in front and froze the
    /// list, the ring and the notch until it was found (user's report, 2026-12-31: "i cannot customise or close").
    private func pick(for folder: String?) {
        guard let editor, editor.attachedSheet == nil else { return }
        let choice = NSOpenPanel()
        (choice.canChooseFiles, choice.canChooseDirectories, choice.allowsMultipleSelection) = (true, true, true)
        choice.prompt = "Add"
        editor.makeKeyAndOrderFront(nil)
        choice.beginSheetModal(for: editor) { [weak self, weak choice] response in
            MainActor.assumeIsolated { if response == .OK, let choice { self?.model.add(choice.urls, in: folder) } }
        }
    }
}

extension LauncherController.Model {
    static func isWeb(_ item: String) -> Bool { item.hasPrefix("https://") || item.hasPrefix("http://") }

    /// The words in a ring's middle for an item, nil for its top segment: "chrome", "vsc" (`LauncherRing.short`), clear of the segments.
    func pill(_ item: String?, back: Bool, of count: Int) -> String {
        guard let item else { return back ? "back" : "customise" }
        let name = name(of: item)
        return Self.short((item.hasSuffix(".app") ? LauncherRing.short(name) : name).lowercased(), within: LauncherRing.nameWidth(count) - 20)
    }

    /// "bluetooth file…": a long name stays clear of the segments.
    static func short(_ name: String, within width: Double) -> String {
        let font = [NSAttributedString.Key.font: NSFont.systemFont(ofSize: 12, weight: .semibold)]
        guard (name as NSString).size(withAttributes: font).width > width else { return name }
        var cut = name
        while !cut.isEmpty, (cut + "…" as NSString).size(withAttributes: font).width > width { cut.removeLast() }
        return cut.trimmingCharacters(in: .whitespaces) + "…"
    }

    /// What's in the ring, or in one of its folders.
    func list(_ folder: String?) -> [String] { folder.map { folders[$0]?.items ?? [] } ?? items }
    func set(_ list: [String], in folder: String?) { if let folder { folders[folder]?.items = list } else { items = list } }

    /// Files, folders and apps by their path, web pages by their address; nothing else.
    func add(_ urls: [URL], in folder: String? = nil) {
        set(LauncherRing.adding(urls.compactMap { url in
            guard url.isFileURL else { return Self.isWeb(url.absoluteString) ? url.absoluteString : nil }
            let path = url.standardizedFileURL.path(percentEncoded: false)
            return path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
        }, to: list(folder)), in: folder)
    }

    /// An app from the list: in, or out again.
    func toggle(_ path: String, in folder: String?) {
        let now = list(folder)
        set(now.contains(path) ? now.filter { $0 != path } : LauncherRing.adding([path], to: now), in: folder)
    }

    func remove(_ item: String, in folder: String?) {
        set(list(folder).filter { $0 != item }, in: folder)
        folders[item] = nil
    }

    /// A new, empty folder at the end of the ring; its id.
    func makeFolder() -> String? {
        guard items.count < LauncherRing.most else { return nil }
        let id = "folder:" + UUID().uuidString
        folders[id] = Folder()
        items.append(id)
        return id
    }

    func isThere(_ item: String) -> Bool { folders[item] != nil || Self.isWeb(item) || FileManager.default.fileExists(atPath: item) }

    func icon(_ index: Int) -> NSImage {
        guard index > 0, shown.indices.contains(index - 1) else { return inside == nil ? Self.own : Self.back }
        return icon(of: shown[index - 1])
    }

    func icon(of item: String) -> NSImage {
        if let folder = folders[item] { return folder.symbol.map { Self.tile($0) } ?? Self.tile(of: folder.items.prefix(4).map { icon(of: $0) }) }
        // A site's own icon would have to be fetched: a globe, and nothing goes out.
        return Self.isWeb(item) ? Self.globe : NSWorkspace.shared.icon(forFile: item)
    }

    /// Up to four of what's in a folder, small, on a tile.
    private static func tile(of icons: [NSImage]) -> NSImage {
        NSImage(size: NSSize(width: 256, height: 256), flipped: true) { frame in
            NSColor(MoodyLook.cream).setFill()
            NSBezierPath(roundedRect: frame.insetBy(dx: 25, dy: 25), xRadius: 46, yRadius: 46).fill()
            for (index, icon) in icons.enumerated() {
                let place = CGRect(x: 38 + CGFloat(index % 2) * 92, y: 38 + CGFloat(index / 2) * 92, width: 88, height: 88)
                icon.draw(in: place, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            }
            return true
        }
    }

    private static func tile(_ symbol: String) -> NSImage {
        NSImage(size: NSSize(width: 256, height: 256), flipped: false) { frame in
            NSColor(MoodyLook.cream).setFill()
            NSBezierPath(roundedRect: frame.insetBy(dx: 25, dy: 25), xRadius: 46, yRadius: 46).fill()
            guard let picture = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 120, weight: .regular)) else { return true }
            let scale = min(136 / picture.size.width, 136 / picture.size.height), size = CGSize(width: picture.size.width * scale, height: picture.size.height * scale)
            picture.draw(in: CGRect(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2, width: size.width, height: size.height))
            return true
        }
    }

    /// On tiles like an app's, so they show over anything.
    fileprivate static let back = tile("arrow.uturn.backward")
    private static let globe = tile("globe")

    /// Deckhand's logo, its colours turned round (user's ask). Done to the picture: SwiftUI's `colorInvert` left it as it was.
    fileprivate static let own: NSImage = {
        let logo: NSImage = NSApp.applicationIconImage
        var frame = CGRect(x: 0, y: 0, width: 256, height: 256)
        guard let picture = logo.cgImage(forProposedRect: &frame, context: nil, hints: nil) else { return logo }
        let turned = CIImage(cgImage: picture).applyingFilter("CIColorInvert")
        guard let made = CIContext().createCGImage(turned, from: turned.extent) else { return logo }
        return NSImage(cgImage: made, size: NSSize(width: 256, height: 256))
    }()
}

/// A piece of the circle with rounded corners, or (`index` nil) all of them. A single one is the whole circle (user's ask, 2027-01-01).
private struct Segment: Shape {
    let index: Double?, count: Int
    static let round = 9.0, gap = 5.0

    func path(in rect: CGRect) -> Path {
        if let index { return piece(index, in: rect) }
        var all = Path()
        for index in 0..<count { all.addPath(piece(Double(index), in: rect)) }
        return all
    }

    private func piece(_ index: Double, in rect: CGRect) -> Path {
        if count == 1 {
            let circle = { (radius: Double) in Path(ellipseIn: CGRect(x: rect.midX - radius, y: rect.midY - radius, width: 2 * radius, height: 2 * radius)) }
            return circle(LauncherRing.outer(1)).subtracting(circle(LauncherRing.inner(1)))
        }
        let inset = Self.round / 2, inner = LauncherRing.inner(count) + inset, outer = LauncherRing.outer(count) - inset, side = (Self.gap + Self.round) / 2
        let middle = CGPoint(x: rect.midX, y: rect.midY), degrees = LauncherRing.degrees(index, of: count) - 90, half = 180 / Double(count)
        // The gap is as wide outside as in.
        func reach(_ radius: Double) -> Double { half - asin(side / radius) * 180 / .pi }
        var path = Path()
        path.addArc(center: middle, radius: outer, startAngle: .degrees(degrees - reach(outer)), endAngle: .degrees(degrees + reach(outer)), clockwise: false)
        path.addArc(center: middle, radius: inner, startAngle: .degrees(degrees + reach(inner)), endAngle: .degrees(degrees - reach(inner)), clockwise: true)
        path.closeSubpath()
        return path.union(path.strokedPath(StrokeStyle(lineWidth: Self.round, lineJoin: .round)))
    }
}

/// One smooth circle of clear paper, its segments told apart by how clear each is: no line, no grain (user's asks, 2026-12-31). What's under the
/// pointer fills with the companion's Azure.
struct LauncherView: View {
    let model: LauncherController.Model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            // What's behind comes through once the ring is out: blurring under a moving one would stall (`GlancePaper`).
            frost.opacity(model.open ? 0.7 : 0).animation(model.open ? .easeOut(duration: 0.2).delay(0.3) : nil, value: model.open)
            ForEach(0..<model.count, id: \.self) { index in
                segment(index)
                    .scaleEffect(model.open ? 1 : 0.05)
                    .opacity(model.open ? 1 : 0)
                    .offset(model.open ? .zero : model.origin)
                    .animation(reduceMotion ? nil : Look.Motion.open.delay(model.open ? Double(index) * 0.018 : 0), value: model.open)
            }
            .id(model.inside)
            .transition(reduceMotion ? .opacity : .scale(scale: 0.4).combined(with: .opacity))
            LauncherMiddle(words: words, angle: model.angle)
                .opacity(model.open ? 1 : 0)
                .offset(model.open ? .zero : model.origin)
                .animation(reduceMotion ? nil : Look.Motion.open, value: model.open)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// What a click here does.
    private var words: String? {
        model.target.map { index in model.pill(index == 0 || !model.shown.indices.contains(index - 1) ? nil : model.shown[index - 1], back: model.inside != nil, of: model.count) }
            ?? (model.stays ? "close" : nil)
    }

    @ViewBuilder private var frost: some View {
        let ring = Segment(index: nil, count: model.count)
        if #available(macOS 26, *) { Color.clear.glassEffect(.clear, in: ring) } else { ring.fill(.ultraThinMaterial) }
    }

    private func segment(_ index: Int) -> some View {
        LauncherSegment(index: index, place: Double(index), count: model.count, icon: model.icon(index), name: model.name(index), on: model.target == index,
                        runs: index > 0 && model.shown.indices.contains(index - 1) && model.running.contains(model.shown[index - 1]), solid: !model.open)
    }
}

/// The companion over the name of what it points at, centred as one.
private struct LauncherMiddle: View {
    let words: String?
    let angle: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        CompanionTriangle(tone: .idle, pulsing: false, angle: angle)
            .animation(reduceMotion ? nil : Look.Motion.press, value: angle)
            .overlay {
                if let words { TinyPill(text: words, tone: .idle, singleLine: true).fixedSize().offset(y: LauncherRing.companionUp + LauncherRing.nameDown) }
            }
            .offset(y: words == nil ? 0 : -LauncherRing.companionUp)
            .animation(reduceMotion ? nil : Look.Motion.press, value: words == nil)
    }
}

/// One segment, in the ring and in its picture in the list's window.
private struct LauncherSegment: View, Animatable {
    let index: Int
    /// Where it is round the ring: between two while it's moved.
    var place: Double
    let count: Int, icon: NSImage, name: String
    let on: Bool, runs: Bool
    /// On its way out of the companion; then clear.
    var solid = false
    nonisolated var animatableData: Double {
        get { place }
        set { place = newValue }
    }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = Segment(index: place, count: count)
        let angle = LauncherRing.degrees(place, of: count) * .pi / 180, reach = LauncherRing.inner(count) + LauncherRing.thickness / 2
        ZStack {
            shape.fill(Paper.warm).opacity(solid ? 1 : LauncherRing.paper(index))
            shape.fill(CompanionTone.idle.color).opacity(on ? 1 : 0)
            Image(nsImage: icon).resizable().interpolation(.high).scaledToFit()
                .frame(width: 40, height: 40)
                .scaleEffect(on ? 1.14 : 1)
                .overlay(alignment: .bottom) {
                    if runs { Circle().fill(.black.opacity(0.8)).stroke(MoodyLook.cream, lineWidth: 1).frame(width: 5, height: 5).offset(y: 4) }
                }
                .offset(x: sin(angle) * reach, y: -cos(angle) * reach)
        }
        .animation(reduceMotion ? nil : Look.Motion.press, value: on)
        .accessibilityElement()
        .accessibilityLabel(name)
        .accessibilityAddTraits(.isButton)
    }
}

/// The ring as it will open, in the list's window (user's ask, 2026-12-31): it changes as the list does, names what's under the
/// pointer, and a click goes into a folder or back. A segment dragged round it takes its new place, the others moving over (user's ask, same day).
private struct LauncherPicture: View {
    let model: LauncherController.Model
    @Binding var folder: String?
    @State private var target: Int?
    @State private var angle = CompanionTriangle.restingAngle
    /// The one being dragged, where it is, and where that drag began.
    @State private var held: (item: String, place: Double, from: CGPoint)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    static let side = 2 * LauncherRing.farthest + 8

    var body: some View {
        let list = model.list(folder), count = list.count + 1
        ZStack {
            // By what's in it, not where: one that moves goes there.
            ForEach(Array(([nil] + list.map(Optional.some)).enumerated()), id: \.element) { index, item in
                let isHeld = item != nil && item == held?.item, place = isHeld ? held?.place ?? Double(index) : Double(index)
                LauncherSegment(index: index, place: place, count: count, icon: item.map { model.icon(of: $0) } ?? (folder == nil ? LauncherController.Model.own : LauncherController.Model.back),
                                name: item.map { model.name(of: $0) } ?? (folder == nil ? "Deckhand" : "Back"), on: target == index, runs: false)
                    .animation(reduceMotion || isHeld ? nil : Look.Motion.open, value: place)
                    .zIndex(isHeld ? 1 : 0)
            }
            LauncherMiddle(words: target.map { model.pill(list.indices.contains($0 - 1) ? list[$0 - 1] : nil, back: folder != nil, of: count) }, angle: angle)
        }
        .frame(width: Self.side, height: Self.side)
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            guard held == nil else { return }
            guard case .active(let point) = phase, let index = segment(at: point, of: count) else { return target = nil }
            aim(at: index, of: count)
        }
        .gesture(DragGesture(minimumDistance: 5).onChanged { drag in
            if held?.from != drag.startLocation {
                guard let index = segment(at: drag.startLocation, of: count), list.indices.contains(index - 1) else { return }
                held = (list[index - 1], Double(index), drag.startLocation)
            }
            guard let item = held?.item, let place = LauncherRing.held(x: drag.location.x - Self.side / 2, y: Self.side / 2 - drag.location.y, of: count) else { return }
            held?.place = place
            let index = Int(place.rounded())
            aim(at: index, of: count)
            let moved = LauncherRing.moving(item, to: index, in: list)
            guard moved != list else { return }
            SoundCues.play(.touch)
            model.set(moved, in: folder)
        }.onEnded { _ in held = nil }.exclusively(before: SpatialTapGesture().onEnded { tap in
            guard let index = segment(at: tap.location, of: count) else { return }
            if index == 0 { folder = nil } else if list.indices.contains(index - 1), model.folders[list[index - 1]] != nil { folder = list[index - 1] }
            target = nil
        }))
        .animation(reduceMotion ? nil : Look.Motion.open, value: list)
    }

    private func aim(at index: Int, of count: Int) {
        guard index != target else { return }
        target = index
        angle = LauncherRing.turn(from: angle, to: LauncherRing.degrees(index, of: count))
    }

    private func segment(at point: CGPoint, of count: Int) -> Int? {
        if case .segment(let index) = LauncherRing.spot(x: point.x - Self.side / 2, y: Self.side / 2 - point.y, of: count) { index } else { nil }
    }
}

/// The ring itself on the left. Beside it what's in it: drag to change the order, ✕ to take one out. The Mac's apps on the right: a click puts one
/// in or takes it out. On the ring's own clear paper (user's asks, 2026-12-31), what's to be read laid double. Files, folders and links can be dropped anywhere on it.
struct LauncherEditor: View {
    static let size = CGSize(width: 836, height: 460)
    let model: LauncherController.Model
    let files: (String?) -> Void
    let close: () -> Void
    @State private var over = false
    @State private var apps: [(name: String, path: String)] = []
    @State private var search = ""
    /// The folder open on the left; nil for the ring itself.
    @State var folder: String?
    /// The icons for that folder, in place of the apps.
    @State var icons = false

    private var list: [String] { model.list(folder) }
    private var isFull: Bool { list.count >= LauncherRing.most }
    private var found: [(name: String, path: String)] { search.isEmpty ? apps : apps.filter { $0.name.localizedCaseInsensitiveContains(search) } }
    private static let quiet = Color.black.opacity(0.8)
    private static let sheet = RoundedRectangle(cornerRadius: Look.Corner.card, style: .continuous)

    /// The paper laid double, so words read over anything behind.
    private struct Laid: ViewModifier {
        func body(content: Content) -> some View { content.background(Paper.warm.opacity(0.75), in: RoundedRectangle(cornerRadius: Look.Corner.tile, style: .continuous)) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if let id = folder {
                    NotchHeaderIcon(symbol: "chevron.left", label: "Back to the ring", hint: "back") { folder = nil }.padding(3).modifier(Laid())
                    Button { icons.toggle() } label: { Image(nsImage: model.icon(of: id)).resizable().frame(width: 26, height: 26) }
                        .buttonStyle(PlayerPressStyle()).modifier(HoverHint(word: "icon")).accessibilityLabel("Change the folder's icon")
                    TextField("Folder name", text: Binding(get: { model.folders[id]?.name ?? "" }, set: { model.folders[id]?.name = String($0.prefix(24)) }))
                        .textFieldStyle(.plain).font(.system(size: 15, weight: .bold))
                        .padding(.horizontal, 8).frame(width: 170, height: 26).modifier(Laid())
                } else {
                    Text("launcher").font(.system(size: 15, weight: .bold)).padding(.horizontal, 8).frame(height: 26).modifier(Laid())
                }
                Text("\(list.count)/\(LauncherRing.most)").font(.system(size: 13)).foregroundStyle(Self.quiet).padding(.horizontal, 8).frame(height: 26).modifier(Laid())
                Spacer()
                NotchHeaderIcon(symbol: "xmark", label: "Close", hint: "close", action: close).padding(3).modifier(Laid())
            }
            .padding(.horizontal, 14).frame(height: 42)
            .contentShape(Rectangle())
            .gesture(WindowDragGesture())
            HStack(spacing: 14) {
                LauncherPicture(model: model, folder: $folder)
                ring.frame(maxWidth: .infinity).modifier(Laid())
                Group {
                    if icons, let folder { LauncherIcons(chosen: model.folders[folder]?.symbol) { model.folders[folder]?.symbol = $0 } } else { all }
                }
                .frame(maxWidth: .infinity).modifier(Laid())
            }
            .padding(.horizontal, 14)
            HStack(spacing: 8) {
                Text(isFull ? "Full: take one out first" : "Drag to reorder. Drop files or links here.").font(.system(size: 12)).foregroundStyle(Self.quiet).padding(.horizontal, 8).frame(height: 26).modifier(Laid())
                Spacer()
                if folder == nil { pill("New folder") { folder = model.makeFolder() }.disabled(isFull) } else { pill(icons ? "Apps" : "Icons") { icons.toggle() } }
                pill("Add files…") { files(folder) }.disabled(isFull)
                pill("Done", action: close).keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 14).frame(height: 48)
        }
        .foregroundStyle(.black)
        .environment(\.stripInk, .black)
        .frame(width: Self.size.width, height: Self.size.height)
        .background {
            ZStack {
                if #available(macOS 26, *) { Color.clear.glassEffect(.clear, in: Self.sheet).opacity(0.7) } else { Self.sheet.fill(.ultraThinMaterial) }
                Self.sheet.fill(Paper.warm).opacity(0.2)
            }
        }
        .clipShape(Self.sheet)
        .overlay(RoundedRectangle(cornerRadius: Look.Corner.card, style: .continuous).strokeBorder(CompanionTone.action.color, lineWidth: over ? 2 : 0))
        .environment(\.colorScheme, .light)
        .onChange(of: folder) { icons = false }
        .dropDestination(for: URL.self) { urls, _ in
            model.add(urls, in: folder)
            return true
        } isTargeted: { over = $0 }
        .task { apps = await Task.detached(priority: .userInitiated) { Self.installed() }.value }
    }

    private var ring: some View {
        List {
            ForEach(Array(list.enumerated()), id: \.element) { index, path in row(index, path) }
                .onMove { from, to in change { $0.move(fromOffsets: from, toOffset: to) } }
                .listRowBackground(Color.clear).listRowSeparator(.hidden).listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 8))
        }
        .listStyle(.plain).scrollContentBackground(.hidden).environment(\.defaultMinListRowHeight, 34)
        .overlay {
            if list.isEmpty { Text("Pick apps on the right").font(.system(size: 13)).foregroundStyle(Self.quiet).allowsHitTesting(false) }
        }
    }

    private var all: some View {
        VStack(spacing: 4) {
            LauncherSearch(prompt: "Search apps", text: $search) { if let first = found.first { model.toggle(first.path, in: folder) } }
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(found, id: \.path) { app in
                        let on = list.contains(app.path)
                        Button { model.toggle(app.path, in: folder) } label: {
                            HStack(spacing: 10) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: app.path)).resizable().frame(width: 24, height: 24)
                                Text(app.name).font(.system(size: 14)).lineLimit(1)
                                Spacer(minLength: 0)
                                Image(systemName: on ? "checkmark.circle.fill" : "plus.circle").font(.system(size: 14))
                                    .foregroundStyle(on ? .black : Self.quiet)
                            }
                            .padding(.horizontal, 14).frame(height: 34).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(isFull && !on).opacity(isFull && !on ? 0.5 : 1)
                        .accessibilityLabel(on ? "Take out \(app.name)" : "Add \(app.name)")
                    }
                }
            }
        }
    }

    private func pill(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 13, weight: .semibold)).padding(.horizontal, 14).frame(height: 28)
                .background(Paper.warm.opacity(0.75), in: Capsule()).contentShape(Capsule())
        }
        .buttonStyle(PlayerPressStyle())
    }

    /// The apps on this Mac, by name.
    nonisolated private static func installed() -> [(name: String, path: String)] {
        let folders = ["/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities", NSHomeDirectory() + "/Applications"]
        return folders.flatMap { folder in
            ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).filter { $0.hasSuffix(".app") && !$0.hasPrefix(".") }
                .map { (name: FileManager.default.displayName(atPath: "\(folder)/\($0)").replacingOccurrences(of: ".app", with: ""), path: "\(folder)/\($0)") }
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func change(_ edit: (inout [String]) -> Void) {
        var now = list
        edit(&now)
        model.set(now, in: folder)
    }

    private func row(_ index: Int, _ item: String) -> some View {
        let there = model.isThere(item), name = model.name(of: item), leads = model.folders[item] != nil
        return HStack(spacing: 10) {
            Image(nsImage: model.icon(of: item)).resizable().frame(width: 24, height: 24)
            Text(there ? name : "\(name), not found").font(.system(size: 14)).lineLimit(1).opacity(there ? 1 : 0.6)
            Spacer(minLength: 0)
            if leads { NotchHeaderIcon(symbol: "chevron.right", label: "Open \(name)", hint: "open") { folder = item } }
            NotchHeaderIcon(symbol: "xmark", label: "Remove \(name)", hint: "remove") { model.remove(item, in: folder) }
        }
        .frame(height: 34)
        .contentShape(Rectangle())
        .accessibilityAction(named: "Move up") { if index > 0 { change { $0.swapAt(index, index - 1) } } }
        .accessibilityAction(named: "Move down") { if index < list.count - 1 { change { $0.swapAt(index, index + 1) } } }
    }
}
