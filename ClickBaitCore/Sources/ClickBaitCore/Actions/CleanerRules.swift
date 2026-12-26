import Foundation

/// What Toolbox's Cleaner may offer from ~/Library (user's ask, 2026-12-26). Careful on purpose: a
/// name it doesn't know is left out, and Apple's and Deckhand's own never appear (Inventory's files are in a cache).
public struct CleanerRules: Sendable {
    public struct App: Sendable, Equatable {
        public let id: String, name: String
        public init(id: String, name: String) { (self.id, self.name) = (id, name) }
    }

    let installed: [App]
    let running: [App]
    /// Names of launch agents, daemons and helpers: makers with something here that isn't an app.
    let helpers: [String]

    public init(installed: [App], running: [App], helpers: [String]) {
        (self.installed, self.running, self.helpers) = (installed, running, helpers)
    }

    /// Caches not named after an app that are only downloads or builds, made again when needed; and the
    /// start of the bundle identifiers that use them.
    static let known = ["Google": "com.google.", "Firefox": "org.mozilla.", "Mozilla": "org.mozilla.", "Homebrew": "", "pip": "", "Yarn": "", "CocoaPods": "",
                        "go-build": "", "node-gyp": "", "typescript": "", "electron": "", "deno": "", "uv": ""]

    /// A cache or log folder that may be offered.
    public func offers(_ entry: String) -> Bool {
        guard !Self.isOurs(entry) else { return false }
        return Self.identifier(entry) != nil || Self.known[entry] != nil
            || installed.contains { Self.same($0.id, entry) || (AppLeftovers.distinctive($0.name) && $0.name == entry) }
    }

    /// What to call it: its app's name, else its own.
    public func name(of entry: String) -> String { installed.first { Self.same($0.id, entry) }?.name ?? entry }

    /// Its app is open: its cache is in use.
    public func isInUse(_ entry: String) -> Bool {
        running.contains { app in
            if Self.same(app.id, entry) || app.name == entry || entry.lowercased().hasPrefix(app.id.lowercased() + ".") { return true }
            guard let start = Self.known[entry], !start.isEmpty else { return false }
            return app.id.lowercased().hasPrefix(start)
        }
    }

    /// The gone app a settings or support entry belonged to, by its bundle identifier; nil when it isn't
    /// surely one: anything here by the same maker keeps it.
    public func leftover(_ entry: String) -> String? {
        var name = entry
        for ending in [".plist", ".savedState", ".binarycookies"] where name.hasSuffix(ending) { name.removeLast(ending.count) }
        guard !Self.isOurs(name), let id = Self.identifier(name) else { return nil }
        let maker = Self.maker(id)
        let here = (installed + running).map(\.id) + helpers
        return here.contains { Self.maker($0) == maker } ? nil : id
    }

    /// "com.maker.app", three parts or more, as apps are named; not Apple's groups or a team's containers.
    static func identifier(_ entry: String) -> String? {
        let parts = entry.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 3, (2...6).contains(parts[0].count), parts[0].allSatisfy({ $0.isLetter && $0.isLowercase }), parts[0] != "group",
              parts.allSatisfy({ part in !part.isEmpty && part.allSatisfy { $0.isLetter || $0.isNumber || "-_".contains($0) } }) else { return nil }
        return entry
    }

    static func isOurs(_ entry: String) -> Bool {
        let name = entry.lowercased()
        return name.hasPrefix("com.apple.") || name.hasPrefix(".") || name.contains("clickbait") || name.contains("deckhand")
    }

    private static func maker(_ id: String) -> String { id.lowercased().split(separator: ".").prefix(2).joined(separator: ".") }
    private static func same(_ a: String, _ b: String) -> Bool { a.caseInsensitiveCompare(b) == .orderedSame }
}
