import AppKit
import ClickBaitCore
import SwiftUI

/// Finds what can go from ~/Library (`CleanerRules`), and big files in the user's own folders, and moves what was ticked to the Trash: never
/// deleted, never by itself.
enum MacCleaner {
    enum Kind: String, CaseIterable, Sendable { case big = "big files", caches, logs, leftovers }

    struct Item: Identifiable, Sendable, Equatable {
        let kind: Kind
        /// The entry's own name, a gone app's identifier, or a big file's path.
        let key: String
        let name: String
        let places: [URL]
        let bytes: Int64
        let inUse: Bool
        var id: String { "\(kind.rawValue)/\(key)" }
    }

    static let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
    /// Under this, a cache or log isn't worth a row.
    private static let least: Int64 = 1_000_000

    @MainActor static func rules() async -> CleanerRules {
        let running = NSWorkspace.shared.runningApplications.compactMap { app in app.bundleIdentifier.map { CleanerRules.App(id: $0, name: app.localizedName ?? "") } }
        return await Task.detached {
            let installed = AppRemover.applications().compactMap { url in
                Bundle(url: url)?.bundleIdentifier.map { CleanerRules.App(id: $0, name: url.deletingPathExtension().lastPathComponent) }
            }
            let helpers = ["/Library/LaunchDaemons", "/Library/LaunchAgents", "/Library/PrivilegedHelperTools", library.appending(path: "LaunchAgents").path]
                .flatMap { (try? FileManager.default.contentsOfDirectory(atPath: $0)) ?? [] }
            return CleanerRules(installed: installed, running: running, helpers: helpers)
        }.value
    }

    /// `known`: macOS knows an app by that identifier, wherever it is.
    static func find(in library: URL, rules: CleanerRules, known: (String) -> Bool) -> [Item] {
        func entries(_ folder: String) -> [URL] {
            ((try? FileManager.default.contentsOfDirectory(at: library.appending(path: folder), includingPropertiesForKeys: [.isSymbolicLinkKey])) ?? [])
                .filter { (try? $0.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false }
        }
        var found: [Item] = []
        for (kind, folder) in [(Kind.caches, "Caches"), (.logs, "Logs")] {
            for url in entries(folder) where rules.offers(url.lastPathComponent) && !keepsWork(url) {
                let name = url.lastPathComponent, bytes = AppRemover.size(url)
                if bytes >= least { found.append(Item(kind: kind, key: name, name: rules.name(of: name), places: [url], bytes: bytes, inUse: rules.isInUse(name))) }
            }
        }
        var gone: [String: [URL]] = [:]
        // Not Containers: only looking in there makes macOS ask about other apps' data.
        for folder in ["Application Support", "Preferences", "Saved Application State", "HTTPStorages", "WebKit"] {
            for url in entries(folder) { if let id = rules.leftover(url.lastPathComponent) { gone[id, default: []].append(url) } }
        }
        found += gone.filter { !known($0.key) }.map { id, places in
            Item(kind: .leftovers, key: id, name: id, places: places, bytes: places.reduce(0) { $0 + AppRemover.size($1) }, inUse: false)
        }
        return found.sorted { ($0.bytes, $1.name) > ($1.bytes, $0.name) }
    }

    /// JetBrains' editors and Android Studio keep the history of your edits in their cache.
    private static func keepsWork(_ url: URL) -> Bool {
        func folders(_ at: URL) -> [URL] { (try? FileManager.default.contentsOfDirectory(at: at, includingPropertiesForKeys: nil)) ?? [] }
        return folders(url).contains { $0.lastPathComponent == "LocalHistory" || FileManager.default.fileExists(atPath: $0.appending(path: "LocalHistory").path) }
    }

    /// What some folders hold, and the files in them worth a look.
    struct Survey: Sendable {
        var bytes: Int64 = 0
        var big: [Item] = []
    }

    /// Photo, music and TV libraries: their apps look after them, and macOS asks before anyone reads them.
    private static let libraries: Set<String> = ["photoslibrary", "musiclibrary", "tvlibrary", "photolibrary", "aplibrary"]

    /// Adds up `roots` without hidden files, the folders named in `skipping` at their top, or media
    /// libraries. A package counts as one file; an app is never offered (Uninstall does that).
    static func survey(_ roots: [URL], skipping: Set<String> = [], least: Int64 = 100_000_000) -> Survey {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isPackageKey, .totalFileAllocatedSizeKey]
        var found = Survey()
        func offer(_ url: URL, _ bytes: Int64) {
            guard bytes >= least, url.pathExtension != "app" else { return }
            found.big.append(Item(kind: .big, key: url.path, name: url.lastPathComponent, places: [url], bytes: bytes, inUse: false))
        }
        for root in roots {
            guard let walk = FileManager.default.enumerator(at: root, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles) else { continue }
            var package: (url: URL, level: Int, bytes: Int64)?
            func next() -> Bool {
                guard !Task.isCancelled, let url = walk.nextObject() as? URL else { return false }
                if let open = package, walk.level <= open.level { offer(open.url, open.bytes); package = nil }
                if libraries.contains(url.pathExtension) || (walk.level == 1 && skipping.contains(url.lastPathComponent)) { walk.skipDescendants(); return true }
                let values = try? url.resourceValues(forKeys: keys), bytes = Int64(values?.totalFileAllocatedSize ?? 0)
                found.bytes += bytes
                if package != nil { package?.bytes += bytes }
                else if values?.isPackage == true { package = (url, walk.level, bytes) }
                else if values?.isRegularFile == true { offer(url, bytes) }
                return true
            }
            while autoreleasepool(invoking: next) {}
            if let open = package { offer(open.url, open.bytes) }
        }
        found.big.sort { ($0.bytes, $1.key) > ($1.bytes, $0.key) }
        return found
    }

    /// The same off the main thread, stopped when its page goes; nil then.
    @MainActor static func surveyed(_ roots: [URL], skipping: Set<String> = []) async -> Survey? {
        let work = Task.detached(priority: .utility) { survey(roots, skipping: skipping) }
        let found = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
        return Task.isCancelled ? nil : found
    }

    /// What was ticked, less what has been opened since.
    @MainActor static func clean(_ items: [Item]) async -> String {
        let rules = await rules()
        let free = items.filter { item in
            switch item.kind {
            case .big: true
            case .leftovers: rules.leftover(item.key) != nil
            case .caches, .logs: !rules.isInUse(item.key)
            }
        }
        let places = free.flatMap(\.places).filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !places.isEmpty else { return "nothing moved, those apps are open now" }
        do {
            _ = try await NSWorkspace.shared.recycle(places)
            Log.app.notice("Cleaner moved \(places.count, privacy: .public) items to the Trash")
            return "moved \(size(free.reduce(0) { $0 + $1.bytes })) to the Trash ✓ empty it to free the space"
        } catch { return "couldn't move all of it: \(error.localizedDescription)" }
    }

    static func size(_ bytes: Int64) -> String {
        if (100_000_000_000..<1_000_000_000_000).contains(bytes) { return "\(Int((Double(bytes) / 1_000_000_000).rounded())) GB" }  // no "802.92 GB"
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

/// Toolbox's Cleaner; `whole`, Manager's Storage (user's ask, 2026-12-27): what fills the disk, and big files too.
struct CleanerPage: View {
    var whole = false
    @State var items: [MacCleaner.Item]?
    /// The user's own folders, once looked through.
    @State var files: MacCleaner.Survey?
    @State var apps: Int64?
    @State var disk = (free: Int64(0), total: Int64(0))
    @State var kind: MacCleaner.Kind?
    /// macOS asks before anyone reads Desktop, Documents and Downloads, so the first look is the user's own click.
    @AppStorage("storageLooksInFolders") private var looks = false
    @State var ticked: Set<String> = []
    @State private var asking = false
    @State private var moving = false

    private var picked: MacCleaner.Kind { kind ?? (whole ? .big : .caches) }
    private var all: [MacCleaner.Item] { (files?.big ?? []) + (items ?? []) }
    private var shown: [MacCleaner.Item] { all.filter { $0.kind == picked } }
    private var chosen: [MacCleaner.Item] { all.filter { ticked.contains($0.id) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if whole { split }
            HStack(spacing: 8) {
                ForEach(MacCleaner.Kind.allCases.filter { whole || $0 != .big }, id: \.self) { choice in
                    let bytes = all.filter { $0.kind == choice }.reduce(0) { $0 + $1.bytes }
                    Button(choice.rawValue.prefix(1).uppercased() + choice.rawValue.dropFirst() + (bytes > 0 ? "  \(MacCleaner.size(bytes))" : "")) { kind = choice }
                        .buttonStyle(PaperButtonStyle(selected: picked == choice, compact: true))
                        .accessibilityAddTraits(picked == choice ? .isSelected : [])
                }
                Spacer()
                let free = shown.filter { !$0.inUse }.map(\.id)
                if free.count > 1, picked != .big {
                    let all = ticked.isSuperset(of: free)
                    Button(all ? "Untick all" : "Tick all") { if all { ticked.subtract(free) } else { ticked.formUnion(free) } }
                        .buttonStyle(PaperButtonStyle(compact: true))
                }
            }
            Text(says).font(.system(size: 13)).foregroundStyle(Paper.soft)
            if picked == .big, files == nil, !looks {
                VStack(spacing: 8) {
                    Text("macOS asks before Deckhand reads your Desktop, Documents and Downloads.").font(.system(size: 13))
                    Button("Look for big files") { looks = true }.buttonStyle(PaperButtonStyle(selected: true))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if picked == .big ? files == nil : items == nil {
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Adding up the sizes…").font(.system(size: 13)) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if shown.isEmpty {
                Text(picked == .big ? "Nothing over 100 MB in what Deckhand can read." : "Nothing to clean here.").font(.system(size: 15)).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView { VStack(spacing: 4) { ForEach(shown) { row($0) } } }
            }
            Group {
                if moving { HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Moving to the Trash…").font(.system(size: 13)) } }
                else if asking { AskDelete(question: "Move \(total) to the Trash?", yes: clean, no: { asking = false }) }
                else {
                    HStack {
                        Text(chosen.isEmpty ? "Nothing ticked" : "\(chosen.count) ticked, \(total)").font(.system(size: 13))
                        Spacer()
                        Button("Move to Trash") { asking = true }.buttonStyle(PaperButtonStyle(selected: !chosen.isEmpty)).disabled(chosen.isEmpty)
                    }
                }
            }
            .frame(height: 32)
        }
        .foregroundStyle(NotchPalette.text)
        .task {
            guard items == nil else { return }
            try? await Task.sleep(for: .milliseconds(350))  // once the card has grown
            await load()
        }
        .task(id: looks) {
            guard whole, files == nil else { return }
            disk = await Task.detached { MacStats.disk() }.value
            let home = FileManager.default.homeDirectoryForCurrentUser
            if apps == nil { apps = await MacCleaner.surveyed([URL(filePath: "/Applications"), home.appending(path: "Applications")])?.bytes }
            guard looks, !Task.isCancelled else { return }
            files = await MacCleaner.surveyed([home, URL(filePath: "/Users/Shared")], skipping: ["Library", "Applications"])
        }
    }

    /// The whole disk: apps, the user's files, everything else, and what's free.
    private var split: some View {
        let used = max(0, disk.total - disk.free), known = min(used, (apps ?? 0) + (files?.bytes ?? 0))
        let parts = [("Apps", apps), ("Your files", files?.bytes), ("macOS and the rest", disk.total > 0 && apps != nil && files != nil ? used - known : nil)]
        return VStack(spacing: 5) {
            ShareBar(shares: disk.total > 0 ? [Double(apps ?? 0), Double(files?.bytes ?? 0), Double(used - known)].map { $0 / Double(disk.total) } : [])
            HStack(spacing: 16) {
                ForEach(parts.indices, id: \.self) { index in
                    ShareKey(name: parts[index].0, value: parts[index].1.map(MacCleaner.size) ?? "…", shade: index).fixedSize()
                }
                Spacer(minLength: 0)
                if disk.total > 0 { ShareKey(name: "Free", value: MacCleaner.size(disk.free), shade: 4).fixedSize() }
            }
        }
    }

    private var total: String { MacCleaner.size(chosen.reduce(0) { $0 + $1.bytes }) }
    private var says: String {
        switch picked {
        case .big: "Files over 100 MB in your own folders, not your photo or music library."
        case .caches: "Copies apps keep to be quicker. They make them again."
        case .logs: "Notes apps write about what they did."
        case .leftovers: "Settings and files from apps that seem to be gone. Look before you tick."
        }
    }

    private func row(_ item: MacCleaner.Item) -> some View {
        let on = ticked.contains(item.id)
        return Button { if on { ticked.remove(item.id) } else { ticked.insert(item.id) } } label: {
            HStack(spacing: 10) {
                Image(systemName: on ? "checkmark.square.fill" : "square").font(.system(size: 15))
                Text(item.name).lineLimit(1).truncationMode(.middle).layoutPriority(1)
                if item.kind == .big, let folder = item.places.first?.deletingLastPathComponent() {
                    Text(folder.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")).lineLimit(1).truncationMode(.middle).foregroundStyle(NotchPalette.tertiary)
                }
                Spacer()
                if item.inUse { Text("Open now, quit it first").foregroundStyle(NotchPalette.secondary) }
                Text(MacCleaner.size(item.bytes)).monospacedDigit().foregroundStyle(NotchPalette.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(item.inUse || moving)
        .toolRow()
        .help(item.places.map(\.path).joined(separator: "\n"))
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func load() async {
        let rules = await MacCleaner.rules()
        items = await Task.detached(priority: .userInitiated) {
            MacCleaner.find(in: MacCleaner.library, rules: rules) { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil }
        }.value
    }

    private func clean() {
        let going = chosen
        (asking, moving) = (false, true)
        Task {
            ToolHooks.say(await MacCleaner.clean(going))
            ticked = []
            let gone = Set(going.filter { item in item.kind == .big && !item.places.contains { FileManager.default.fileExists(atPath: $0.path) } }.map(\.id))
            files?.bytes -= going.filter { gone.contains($0.id) }.reduce(0) { $0 + $1.bytes }
            files?.big.removeAll { gone.contains($0.id) }
            await load()
            moving = false
        }
    }
}
