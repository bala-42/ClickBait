import AppKit
import ClickBaitCore
import OSLog
import SwiftUI
import UniformTypeIdentifiers

enum ToolAction { case note, markup }

/// Uninstaller (Tools): an app chosen on its card (`UninstallPage`), its leftovers found (`AppLeftovers`), and
/// after a card's yes, the app (quit first) and all of them moved to the Trash — not deleted.
@MainActor
enum AppRemover {
    struct Plan: Sendable {
        let app: URL
        let name: String
        let bundleID: String
        let leftovers: [URL]
        let bytes: Int64
    }

    /// An app that may be taken out.
    struct Installed: Identifiable, Sendable {
        let url: URL
        let name: String
        let icon: CGImage?
        var id: URL { url }
    }

    /// Those in the Applications folders and one folder down, by name.
    nonisolated static func installed() -> [Installed] {
        applications().filter { AppLeftovers.removable(bundleID: Bundle(url: $0)?.bundleIdentifier, path: $0.resolvingSymlinksInPath().path) }
            .map { Installed(url: $0, name: $0.deletingPathExtension().lastPathComponent, icon: icon($0)) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    nonisolated static func applications() -> [URL] {
        let files = FileManager.default
        func inside(_ folder: URL) -> [URL] { (try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)) ?? [] }
        let top = [URL(fileURLWithPath: "/Applications"), files.homeDirectoryForCurrentUser.appending(path: "Applications")].flatMap(inside)
        let all = top + top.filter { $0.pathExtension.isEmpty && $0.hasDirectoryPath }.flatMap(inside)
        return all.filter { $0.pathExtension == "app" }
    }

    /// Drawn here, off the main thread: sixteen at once stopped the card growing.
    nonisolated private static func icon(_ app: URL) -> CGImage? {
        var size = CGRect(x: 0, y: 0, width: 88, height: 88)
        return NSWorkspace.shared.icon(forFile: app.path).cgImage(forProposedRect: &size, context: nil, hints: nil)
    }

    enum Outcome: Sendable { case ready(Plan), refused(String) }

    nonisolated static func plan(for app: URL) -> Outcome {
        let bundle = Bundle(url: app)
        let name = app.deletingPathExtension().lastPathComponent
        guard let bundleID = bundle?.bundleIdentifier, AppLeftovers.removable(bundleID: bundleID, path: app.path) else {
            return .refused("\(name) is part of macOS (or Deckhand), so it stays")
        }
        let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
        var found = AppLeftovers.places(bundleID: bundleID, name: name).map { library.appending(path: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
        for folder in AppLeftovers.scanned {
            let url = library.appending(path: folder)
            for entry in (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? [] where AppLeftovers.belongs(entry, bundleID: bundleID) {
                found.append(url.appending(path: entry))
            }
        }
        let bytes = ([app] + found).reduce(Int64(0)) { $0 + size($1) }
        return .ready(Plan(app: app, name: name, bundleID: bundleID, leftovers: found, bytes: bytes))
    }

    /// Quits the app if it runs, then moves it and its leftovers to the Trash.
    static func remove(_ plan: Plan) async -> String {
        for running in NSRunningApplication.runningApplications(withBundleIdentifier: plan.bundleID) {
            running.terminate()
            for _ in 0..<20 where !running.isTerminated { try? await Task.sleep(for: .milliseconds(250)) }
            if !running.isTerminated { return "\(plan.name) is still open — quit it, then try again" }
        }
        do {
            _ = try await NSWorkspace.shared.recycle([plan.app] + plan.leftovers)
            Log.app.notice("Uninstalled an app with \(plan.leftovers.count, privacy: .public) leftovers")
            return "moved \(plan.name) and \(plan.leftovers.count) leftover\(plan.leftovers.count == 1 ? "" : "s") to the Trash ✓"
        } catch {
            return "couldn't move \(plan.name) to the Trash: \(error.localizedDescription)"
        }
    }

    nonisolated static func size(_ url: URL) -> Int64 {
        guard let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.totalFileAllocatedSizeKey]) else {
            return Int64((try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize) ?? 0)
        }
        var total: Int64 = Int64((try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize) ?? 0)
        for case let file as URL in enumerator { total += Int64((try? file.resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize) ?? 0) }
        return total
    }
}
