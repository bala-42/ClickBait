import AppKit
import ClickBaitCore
import OSLog
import SwiftUI
import UniformTypeIdentifiers

/// Brightness (a tool in Toolbox): the screen's and the keyboard's.
struct BrightnessPage: View {
    @State private var screen = SystemBrightness.read()
    @State private var keyboard = KeyboardBrightness.read()

    var body: some View {
        VStack(spacing: 14) {
            LevelBar(title: "Screen", symbol: "sun.max.fill", value: screen) { level in
                if SystemBrightness.write(level) { screen = level }
            }
            LevelBar(title: "Keyboard", symbol: "light.max", value: keyboard) { level in
                if KeyboardBrightness.write(level) { keyboard = level }
            }
        }
        .padding(EdgeInsets(top: 4, leading: 4, bottom: 8, trailing: 4))
    }
}

/// A big bar you drag, filled as far as its level.
private struct LevelBar: View {
    let title: String
    let symbol: String
    /// Nil when this Mac hasn't got it.
    let value: Double?
    let set: (Double) -> Void

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Paper.ink.opacity(0.09)
                Color.white.opacity(0.72).frame(width: geometry.size.width * (value ?? 0))
                HStack(spacing: 14) {
                    Image(systemName: symbol).font(.system(size: 30, weight: .medium)).frame(width: 40)
                    Text(title).font(.system(size: 20, weight: .bold))
                    Spacer()
                    Text(value.map { "\(Int(($0 * 100).rounded()))%" } ?? "Not on this Mac")
                        .font(.system(size: value == nil ? 15 : 28, weight: .semibold).monospacedDigit())
                }
                .foregroundStyle(Paper.ink)
                .padding(.horizontal, 22)
            }
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                if value != nil { set(min(1, max(0, drag.location.x / geometry.size.width))) }
            })
        }
        .accessibilityElement()
        .accessibilityLabel(title)
        .accessibilityValue(value.map { "\(Int(($0 * 100).rounded())) percent" } ?? "Not on this Mac")
        .accessibilityAdjustableAction { direction in
            if let value { set(min(1, max(0, value + (direction == .increment ? 0.1 : -0.1)))) }
        }
    }
}

enum ToolAction { case cleaning, note, markup }

/// Cleaning mode (Tools), in the notch (user's choice, 2026-11-03: not the whole screen): the
/// keyboard locked, and clicks and scrolling anywhere but the notch (`InputInterceptor.lockKeys`),
/// the screen left as it is; the notch stays open on a card with a clock and Done. It ends itself
/// after five minutes, in case.
@MainActor @Observable
final class CleaningMode {
    static let shared = CleaningMode()
    @ObservationIgnored var lock: (Bool) -> Void = { _ in }
    private(set) var startedAt: Date?
    var on: Bool { startedAt != nil }
    @ObservationIgnored private var timeout: Task<Void, Never>?

    func start() {
        guard !on else { return }
        startedAt = Date()
        lock(true)
        Log.app.notice("Cleaning mode on")
        timeout = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(300))
            guard !Task.isCancelled else { return }
            self?.stop()
        }
    }

    func stop() {
        guard on else { return }
        timeout?.cancel()
        startedAt = nil
        lock(false)
        Log.app.notice("Cleaning mode off")
    }
}

/// The notch's card while cleaning: what's locked, how long, and Done.
struct CleaningCard: View {
    let cleaning: CleaningMode

    var body: some View {
        HStack(spacing: 16) {
            Image(systemName: "sparkles").font(.system(size: 24)).foregroundStyle(Paper.pen)
            VStack(alignment: .leading, spacing: 4) {
                Text("Cleaning mode").font(.system(size: 13, weight: .semibold))
                Text("Keyboard and clicks locked — wipe away.").font(.system(size: 13)).foregroundStyle(NotchPalette.secondary)
            }
            Spacer()
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(AgentLive.clock(context.date.timeIntervalSince(cleaning.startedAt ?? context.date)))
                    .font(.system(size: 13, weight: .medium).monospacedDigit()).foregroundStyle(NotchPalette.secondary)
            }
            Button { cleaning.stop() } label: {
                Text("Done").font(.system(size: 13, weight: .semibold)).foregroundStyle(NotchPalette.well)
                    .padding(.horizontal, 20).frame(height: 30).background(Capsule().fill(NotchPalette.text))
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 104)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Paper.ink.opacity(0.06)))
        .foregroundStyle(NotchPalette.text)
    }
}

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
