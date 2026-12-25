import AppKit
import ClickBaitCore
import CoreServices
import Observation
import OSLog
import SwiftUI

/// Undo, a tool in Toolbox (user's ask, 2026-12-25; adapted from Veylit, MIT, see
/// THIRD_PARTY_NOTICES.md): apps quit, and files moved, renamed or trashed in Finder, each with a
/// way back. Off until it's turned on in its card. Names and places only, in memory only: gone
/// after a day, or when Deckhand quits.
@MainActor @Observable
final class UndoHistory {
    static let shared = UndoHistory()
    enum What: Equatable {
        case quit(bundleID: String)
        case files(FileMove.Kind, [FileMove])
    }
    struct Entry: Identifiable, Equatable {
        let id = UUID()
        var name: String
        var what: What
        let at: Date
    }

    private(set) var entries: [Entry] = []
    private(set) var on: Bool
    /// Being put back now.
    private(set) var busy = false
    private static let key = "settings.undoHistory"
    private static let keep = 100, lifetime: TimeInterval = 24 * 3600
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var stream: FSEventStreamRef?
    /// Apps with windows, seen in front or running: background helpers quitting aren't listed.
    @ObservationIgnored private var regular: Set<String> = []
    @ObservationIgnored private var finderLeft = Date.distantPast
    @ObservationIgnored private var shuttingDown = false
    /// The moves this makes itself.
    @ObservationIgnored private var mine: Set<FileMove> = []

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        on = defaults.bool(forKey: Self.key)
    }

    /// At launch: watches only if it was turned on.
    func start() { if on { watch() } }

    func turn(on: Bool) {
        self.on = on
        defaults.set(on, forKey: Self.key)
        if on { watch() } else { stop() }
    }

    func clear() { entries = [] }

    // MARK: Watching

    private func watch() {
        guard observers.isEmpty else { return }
        regular = Set(NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.compactMap(\.bundleIdentifier))
        observe(NSWorkspace.didActivateApplicationNotification) { history, app in
            if let app, app.activationPolicy == .regular, let id = app.bundleIdentifier { history.regular.insert(id) }
        }
        observe(NSWorkspace.didLaunchApplicationNotification) { history, app in
            history.entries.removeAll { $0.what == .quit(bundleID: app?.bundleIdentifier ?? "") }
        }
        observe(NSWorkspace.didDeactivateApplicationNotification) { history, app in
            if app?.bundleIdentifier == "com.apple.finder" { history.finderLeft = Date() }
        }
        observe(NSWorkspace.didTerminateApplicationNotification) { history, app in
            guard let app, let id = app.bundleIdentifier else { return }
            history.quit(id, name: app.localizedName ?? id)
        }
        // Shutting down quits everything, which isn't something to undo. It can be cancelled, though.
        observe(NSWorkspace.willPowerOffNotification) { history, _ in
            history.shuttingDown = true
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(90))
                history.shuttingDown = false
            }
        }
        watchFiles()
        Log.app.notice("Undo history on")
    }

    private func observe(_ name: Notification.Name, _ act: @escaping @MainActor (UndoHistory, NSRunningApplication?) -> Void) {
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated { if let self { act(self, app) } }
        })
    }

    private func stop() {
        observers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        observers = []
        if let stream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }
        stream = nil
        entries = []
        Log.app.notice("Undo history off")
    }

    /// Used on the stream's own queue only.
    private final class Watcher { var finder = MoveFinder() }

    private func watchFiles() {
        let folders = ["Desktop", "Documents", "Downloads", "Movies", "Music", "Pictures", ".Trash", "Library/Mobile Documents/com~apple~CloudDocs"]
            .map { "\(NSHomeDirectory())/\($0)" }
        let watcher = Unmanaged.passRetained(Watcher())
        var context = FSEventStreamContext(version: 0, info: watcher.toOpaque(), retain: nil,
                                           release: { if let info = $0 { Unmanaged<Watcher>.fromOpaque(info).release() } }, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, count, paths, flags, _ in
            guard let info else { return }
            let watcher = Unmanaged<Watcher>.fromOpaque(info).takeUnretainedValue()
            let events = unsafeBitCast(paths, to: CFArray.self) as NSArray
            var moves: [FileMove] = []
            for index in 0..<count where flags[index] & UInt32(kFSEventStreamEventFlagItemRenamed) != 0 {
                guard let event = events[index] as? [String: Any], let path = event[kFSEventStreamEventExtendedDataPathKey as String] as? String,
                      let id = (event[kFSEventStreamEventExtendedFileIDKey as String] as? NSNumber)?.uint64Value else { continue }
                if let move = watcher.finder.add(id: id, path: path) { moves.append(move) }
            }
            guard !moves.isEmpty else { return }
            let found = moves
            Task { @MainActor in UndoHistory.shared.moved(found) }
        }
        let flags = kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagUseExtendedData
        guard let stream = FSEventStreamCreate(nil, callback, &context, folders as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
                                               0.5, UInt32(flags)) else {
            watcher.release()
            return
        }
        FSEventStreamSetDispatchQueue(stream, DispatchQueue(label: "org.clickbait.undo", qos: .utility))
        FSEventStreamStart(stream)
        self.stream = stream
    }

    // MARK: What happened

    private func quit(_ id: String, name: String) {
        guard on, !shuttingDown, regular.contains(id), id != Bundle.main.bundleIdentifier, id != "com.apple.finder" else { return }
        entries.removeAll { $0.what == .quit(bundleID: id) }
        add(Entry(name: name, what: .quit(bundleID: id), at: Date()))
    }

    /// Only what's done in Finder: other apps rename files constantly while saving.
    private func moved(_ found: [FileMove]) {
        let theirs = found.filter { mine.remove($0) == nil }
        guard on, NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder" || Date().timeIntervalSince(finderLeft) < 1.5 else { return }
        record(theirs)
    }

    /// Files moved together come back together.
    func record(_ moves: [FileMove], at now: Date = Date()) {
        let finder = MoveFinder()
        for move in moves {
            let kind = finder.kind(of: move)
            if kind != .rename, let first = entries.first, case .files(kind, let others) = first.what, now.timeIntervalSince(first.at) < 1.5,
               let last = others.last, (last.to as NSString).deletingLastPathComponent == (move.to as NSString).deletingLastPathComponent {
                entries[0].what = .files(kind, others + [move])
                entries[0].name = "\(others.count + 1) files"
            } else {
                add(Entry(name: ((kind == .rename ? move.to : move.from) as NSString).lastPathComponent, what: .files(kind, [move]), at: now))
            }
        }
    }

    private func add(_ entry: Entry) {
        entries.insert(entry, at: 0)
        prune()
    }

    func prune(now: Date = Date()) {
        entries = Array(entries.filter { now.timeIntervalSince($0.at) < Self.lifetime }.prefix(Self.keep))
    }

    // MARK: Back

    /// Reopens the app or puts the files back; says how it went.
    func undo(_ entry: Entry) async -> String {
        guard !busy else { return "still putting the last one back" }
        busy = true
        defer { busy = false }
        switch entry.what {
        case .quit(let id):
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return "\(entry.name) isn't on this Mac any more" }
            guard (try? await NSWorkspace.shared.openApplication(at: url, configuration: .init())) != nil else { return "\(entry.name) didn't open" }
            entries.removeAll { $0.id == entry.id }
            return "\(entry.name) is back ✓"
        case .files(let kind, let moves):
            let back = Array(moves.reversed())
            for move in back { mine.insert(FileMove(from: move.to, to: move.from)) }
            let results = await Task.detached(priority: .userInitiated) { back.map { PutBack.run($0) } }.value
            let left = zip(back, results).filter { $0.1 != nil }
            for (move, _) in left { mine.remove(FileMove(from: move.to, to: move.from)) }
            // What's still out of place stays listed, unless it's gone for good.
            let still = left.filter { $0.1 != .gone }.map(\.0)
            if still.isEmpty {
                entries.removeAll { $0.id == entry.id }
            } else if let index = entries.firstIndex(where: { $0.id == entry.id }) {
                entries[index].what = .files(kind, still.reversed())
            }
            if let why = left.first?.1 { return "couldn't put \(left.count == 1 ? "it" : "\(left.count) of them") back: \(why.text)" }
            return "\(entry.name) \(moves.count == 1 ? "is" : "are") back ✓"
        }
    }
}

extension UndoHistory.Entry {
    var symbol: String {
        switch what {
        case .quit: "macwindow"
        case .files(.trash, _): "trash"
        case .files(.rename, _): "pencil"
        case .files(.move, _): "folder"
        }
    }

    /// "Quit Safari", "Renamed notes.txt from draft.txt", "Moved a.txt from Desktop".
    var words: String {
        func last(_ path: String) -> String { (path as NSString).lastPathComponent }
        switch what {
        case .quit: return "Quit \(name)"
        case .files(.rename, let moves): return "Renamed \(name)" + (moves.first.map { " from \(last($0.from))" } ?? "")
        case .files(let kind, let moves):
            let folder = moves.first.map { last(($0.from as NSString).deletingLastPathComponent) }
            return (kind == .trash ? "Trashed " : "Moved ") + name + (folder.map { " from \($0)" } ?? "")
        }
    }

    var button: String { if case .quit = what { "Reopen" } else { "Put back" } }
}

struct UndoPage: View {
    @Bindable var history = UndoHistory.shared

    var body: some View {
        if !history.on {
            EmptyNote(symbol: "arrow.uturn.backward", title: "Bring back what you closed",
                      words: "Lists apps you quit, and files you move, rename or trash in Finder, for a day. Names only, never saved, never sent.",
                      button: ("Turn on", { history.turn(on: true) }))
        } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    Text("Kept for a day, or until Deckhand quits")
                    Spacer()
                    if !history.entries.isEmpty { Button("Clear") { history.clear() } }
                    Button("Turn off") { history.turn(on: false) }.help("Stops watching and forgets the list")
                }
                .buttonStyle(.plain)
                .font(.system(size: 13))
                if history.entries.isEmpty {
                    EmptyNote(symbol: "checkmark.circle", title: "Nothing to undo", words: "Quit an app, or move a file in Finder, and it waits here.")
                } else {
                    ScrollView { VStack(spacing: 4) { ForEach(history.entries) { row($0) } } }
                }
            }
            .onAppear { history.prune() }
        }
    }

    private func row(_ entry: UndoHistory.Entry) -> some View {
        HStack(spacing: 10) {
            Image(systemName: entry.symbol).frame(width: 18)
            Text(entry.words).lineLimit(1).truncationMode(.middle)
            Spacer()
            Text(entry.at.formatted(.relative(presentation: .named))).foregroundStyle(NotchPalette.tertiary)
            Button(entry.button) { Task { ToolHooks.say(await history.undo(entry)) } }
                .buttonStyle(PaperButtonStyle(compact: true))
                .disabled(history.busy)
        }
        .toolRow()
    }
}
