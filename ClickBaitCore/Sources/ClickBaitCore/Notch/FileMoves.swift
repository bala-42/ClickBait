import Foundation

/// A file that went from one place to another.
public struct FileMove: Hashable, Sendable {
    public enum Kind: Sendable { case move, rename, trash }
    public var from: String, to: String
    public init(from: String, to: String) { (self.from, self.to) = (from, to) }
}

/// Finds moves in a stream of "this file's path changed" events: macOS sends one for the old path
/// and one for the new, sharing the file's ID (adapted from Veylit, MIT; THIRD_PARTY_NOTICES.md).
public struct MoveFinder: Sendable {
    private var waiting: [UInt64: (path: String, at: Date)] = [:]
    let home: String

    public init(home: String = NSHomeDirectory()) { self.home = home }

    public mutating func add(id: UInt64, path: String, at now: Date = Date()) -> FileMove? {
        waiting = waiting.filter { now.timeIntervalSince($0.value.at) < 3 }
        guard let old = waiting.removeValue(forKey: id), old.path != path else { waiting[id] = (path, now); return nil }
        // Coming out of the Trash is itself an undo.
        guard !inTrash(old.path), isPersonal(old.path), isPersonal(path) else { return nil }
        return FileMove(from: old.path, to: path)
    }

    func inTrash(_ path: String) -> Bool { path.hasPrefix(home + "/.Trash/") }

    /// Leaves out hidden files, half-finished downloads and the insides of apps and packages.
    func isPersonal(_ path: String) -> Bool {
        guard path.hasPrefix(home + "/") else { return false }
        var parts = path.dropFirst(home.count).split(separator: "/").map(String.init)
        guard let last = parts.last else { return false }
        if parts.first == ".Trash" { parts.removeFirst() }
        func type(_ name: String) -> String { (name as NSString).pathExtension.lowercased() }
        if last.contains(".sb-") || last.hasPrefix("~$") { return false }
        if ["download", "crdownload", "part", "partial", "tmp"].contains(type(last)) { return false }
        if parts.contains(where: { $0.hasPrefix(".") || $0 == "node_modules" }) { return false }
        let packages = ["app", "photoslibrary", "bundle", "framework", "xcodeproj", "fcpbundle", "band"]
        return !parts.dropLast().contains { packages.contains(type($0)) }
    }

    public func kind(of move: FileMove) -> FileMove.Kind {
        if inTrash(move.to) { return .trash }
        return (move.from as NSString).deletingLastPathComponent == (move.to as NSString).deletingLastPathComponent ? .rename : .move
    }
}

/// Puts a moved file back, never over another one (adapted from Veylit, MIT).
public enum PutBack {
    public enum Failure: Error, Equatable, Sendable {
        case gone, taken, noFolder, blocked
        public var text: String {
            switch self {
            case .gone: "it's been moved or deleted since"
            case .taken: "something with that name is already there"
            case .noFolder: "the folder it came from is gone"
            case .blocked: "macOS didn't allow it; move it back in Finder"
            }
        }
    }

    public static func run(_ move: FileMove) -> Failure? {
        let files = FileManager.default
        // Changing only capitals looks "taken" on most Macs: it's the same file.
        let sameFile = move.from.lowercased() == move.to.lowercased()
        guard sameFile || !files.fileExists(atPath: move.from) else { return .taken }
        guard files.fileExists(atPath: (move.from as NSString).deletingLastPathComponent) else { return .noFolder }
        // Just try it: macOS can refuse to say what's in the Trash yet still allow the move.
        do {
            try files.moveItem(atPath: move.to, toPath: move.from)
            return nil
        } catch CocoaError.fileNoSuchFile, CocoaError.fileReadNoSuchFile {
            return .gone
        } catch CocoaError.fileWriteFileExists {
            return .taken
        } catch {
            return viaFinder(move)
        }
    }

    /// Only Finder may take things out of the Trash without Full Disk Access, so it's asked to.
    private static func viaFinder(_ move: FileMove) -> Failure? {
        let files = FileManager.default
        let folder = (move.from as NSString).deletingLastPathComponent, name = (move.to as NSString).lastPathComponent
        // The Trash adds a number when two names clash, so it may come back under that name first.
        let landed = folder + "/" + name
        guard (move.to as NSString).deletingLastPathComponent == NSHomeDirectory() + "/.Trash", !files.fileExists(atPath: landed) else { return .blocked }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", """
            on run argv
              with timeout of 120 seconds
                tell application "Finder" to move item (item 1 of argv) of trash to folder ((POSIX file (item 2 of argv)) as text)
              end timeout
            end run
            """, name.replacingOccurrences(of: ":", with: "/"), folder]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return .blocked }
        process.waitUntilExit()
        guard process.terminationStatus == 0, files.fileExists(atPath: landed) else { return .blocked }
        if landed != move.from { try? files.moveItem(atPath: landed, toPath: move.from) }
        return nil
    }
}
