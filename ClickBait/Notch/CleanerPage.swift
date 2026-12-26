import AppKit
import ClickBaitCore
import SwiftUI

/// Finds what can go from ~/Library (`CleanerRules`) and moves what was ticked to the Trash: never
/// deleted, never by itself.
enum MacCleaner {
    enum Kind: String, CaseIterable, Sendable { case caches, logs, leftovers }

    struct Item: Identifiable, Sendable, Equatable {
        let kind: Kind
        /// The entry's own name, or a gone app's identifier.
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

    /// What was ticked, less what has been opened since.
    @MainActor static func clean(_ items: [Item]) async -> String {
        let rules = await rules()
        let free = items.filter { $0.kind == .leftovers ? rules.leftover($0.key) != nil : !rules.isInUse($0.key) }
        let places = free.flatMap(\.places).filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !places.isEmpty else { return "nothing moved, those apps are open now" }
        do {
            _ = try await NSWorkspace.shared.recycle(places)
            Log.app.notice("Cleaner moved \(places.count, privacy: .public) items to the Trash")
            return "moved \(size(free.reduce(0) { $0 + $1.bytes })) to the Trash ✓ empty it to free the space"
        } catch { return "couldn't move all of it: \(error.localizedDescription)" }
    }

    static func size(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
}

struct CleanerPage: View {
    @State var items: [MacCleaner.Item]?
    @State var kind = MacCleaner.Kind.caches
    @State var ticked: Set<String> = []
    @State private var asking = false
    @State private var moving = false

    private var shown: [MacCleaner.Item] { (items ?? []).filter { $0.kind == kind } }
    private var chosen: [MacCleaner.Item] { (items ?? []).filter { ticked.contains($0.id) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                ForEach(MacCleaner.Kind.allCases, id: \.self) { choice in
                    let bytes = (items ?? []).filter { $0.kind == choice }.reduce(0) { $0 + $1.bytes }
                    Button(choice.rawValue.capitalized + (bytes > 0 ? "  \(MacCleaner.size(bytes))" : "")) { kind = choice }
                        .buttonStyle(PaperButtonStyle(selected: kind == choice, compact: true))
                        .accessibilityAddTraits(kind == choice ? .isSelected : [])
                }
                Spacer()
                let free = shown.filter { !$0.inUse }.map(\.id)
                if free.count > 1 {
                    let all = ticked.isSuperset(of: free)
                    Button(all ? "Untick all" : "Tick all") { if all { ticked.subtract(free) } else { ticked.formUnion(free) } }
                        .buttonStyle(PaperButtonStyle(compact: true))
                }
            }
            Text(says).font(.system(size: 13)).foregroundStyle(Paper.soft)
            if items == nil {
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Adding up the sizes…").font(.system(size: 13)) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if shown.isEmpty {
                Text("Nothing to clean here.").font(.system(size: 15)).frame(maxWidth: .infinity, maxHeight: .infinity)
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
    }

    private var total: String { MacCleaner.size(chosen.reduce(0) { $0 + $1.bytes }) }
    private var says: String {
        switch kind {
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
                Text(item.name).lineLimit(1).truncationMode(.middle)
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
            await load()
            moving = false
        }
    }
}
