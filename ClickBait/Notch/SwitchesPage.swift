import AppKit
import CoreWLAN
import SwiftUI

/// The Mac's everyday switches (Toolbox, user's ask, 2026-12-26), those the typed orders already
/// have done the same way (`ActionExecutor`).
@MainActor
enum MacSwitches {
    static var dark: Bool { UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark" }
    /// Nil without Wi-Fi hardware.
    static var wifi: Bool? { CWWiFiClient.shared().interface()?.powerOn() }

    private static let desktop = "com.apple.WindowManager" as CFString, hidden = "StandardHideDesktopIcons" as CFString
    /// System Settings' "Show Items: On Desktop"; macOS follows it at once.
    static var icons: Bool {
        get {
            CFPreferencesAppSynchronize(desktop)
            return !CFPreferencesGetAppBooleanValue(hidden, desktop, nil)
        }
        set {
            CFPreferencesSetAppValue(hidden, !newValue as CFBoolean, desktop)
            CFPreferencesAppSynchronize(desktop)
        }
    }

    /// Plugged-in disks and opened disk images; not this Mac's own, nor network folders.
    static var disks: [URL] {
        let keys: Set<URLResourceKey> = [.volumeIsLocalKey, .volumeIsInternalKey, .volumeIsEjectableKey, .volumeIsRemovableKey]
        return (FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: Array(keys), options: .skipHiddenVolumes) ?? []).filter { url in
            guard let values = try? url.resourceValues(forKeys: keys), values.volumeIsLocal == true, url.path.hasPrefix("/Volumes/") else { return false }
            return values.volumeIsEjectable == true || values.volumeIsRemovable == true || values.volumeIsInternal == false
        }
    }

    static func eject() async -> String {
        var stuck: [String] = []
        let all = disks
        for disk in all where FileManager.default.fileExists(atPath: disk.path) {  // one disk's volumes go together
            do { try await FileManager.default.unmountVolume(at: disk, options: [.allPartitionsAndEjectDisk, .withoutUI]) } catch { stuck.append(disk.lastPathComponent) }
        }
        return stuck.isEmpty ? "ejected \(all.count == 1 ? all[0].lastPathComponent : "\(all.count) disks") ✓" : "couldn't eject \(stuck.joined(separator: ", ")), something is using it"
    }

    static func emptyTrash() async throws -> String {
        let count = try await AppleScriptRunner.run("""
            tell application "Finder"
                set found to count of items of trash
                if found > 0 then empty trash
                return found as text
            end tell
            """, app: "Finder")
        return count == "0" ? "the Trash is already empty" : "emptied the Trash ✓"
    }
}

struct SwitchesPage: View {
    @State private var dark = MacSwitches.dark
    @State private var wifi = MacSwitches.wifi
    @State private var icons = MacSwitches.icons
    @State private var disks = MacSwitches.disks.count
    @State private var busy = false
    @State var asking = false

    var body: some View {
        Grid(horizontalSpacing: 12, verticalSpacing: 12) {
            GridRow {
                tile("Dark Mode", dark ? "moon.fill" : "moon", on: dark) {
                    try await ActionExecutor.run(.setDarkMode(!dark))
                    dark.toggle()
                }
                tile("Wi-Fi", wifi == true ? "wifi" : "wifi.slash", on: wifi ?? false, says: wifi == nil ? "Not on this Mac" : nil) {
                    try await ActionExecutor.run(.setWiFi(wifi != true))
                    wifi = wifi != true
                }
                .disabled(wifi == nil)
                tile("Desktop icons", icons ? "menubar.dock.rectangle" : "rectangle", on: icons) {
                    MacSwitches.icons = !icons
                    icons = MacSwitches.icons
                }
            }
            GridRow {
                tile("Eject disks", "eject", says: disks == 0 ? "None plugged in" : disks == 1 ? "1 plugged in" : "\(disks) plugged in") {
                    ToolHooks.say(await MacSwitches.eject())
                    disks = MacSwitches.disks.count
                }
                .disabled(disks == 0)
                tile("Lock screen", "lock", says: "Straight away") { try await ActionExecutor.run(.lockScreen) }
                if asking {
                    VStack(spacing: 8) {
                        Image(systemName: "trash").font(.system(size: 28, weight: .medium))
                        AskDelete(question: "Gone for good?", yes: { asking = false; act { ToolHooks.say(try await MacSwitches.emptyTrash()) } }, no: { asking = false })
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.white.opacity(0.72), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                } else {
                    tile("Empty Trash", "trash", says: "Asks first") { asking = true }
                }
            }
        }
        .foregroundStyle(Paper.ink)
        .task {
            while !Task.isCancelled {  // changed elsewhere, or a disk plugged in
                try? await Task.sleep(for: .seconds(2))
                if !busy { (dark, wifi, icons, disks) = (MacSwitches.dark, MacSwitches.wifi, MacSwitches.icons, MacSwitches.disks.count) }
            }
        }
    }

    private func act(_ work: @escaping () async throws -> Void) {
        guard !busy else { return }
        busy = true
        Task {
            do { try await work() } catch { ToolHooks.say(error.localizedDescription) }
            busy = false
        }
    }

    /// `on` for one that stays on or off; nil for one that just does it.
    private func tile(_ title: String, _ symbol: String, on: Bool? = nil, says: String? = nil, _ work: @escaping () async throws -> Void) -> some View {
        let state = says ?? (on == true ? "On" : "Off")
        return Button { act(work) } label: {
            VStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 28, weight: .medium)).frame(height: 36)
                Text(title).font(.system(size: 16, weight: .bold))
                Text(state).font(.system(size: 13)).foregroundStyle(Paper.soft)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(on == true ? Color.white.opacity(0.72) : Paper.ink.opacity(0.07), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(PlayerPressStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(state)
        .accessibilityAddTraits(.isButton)
    }
}
