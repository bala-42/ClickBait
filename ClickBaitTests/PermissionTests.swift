import AppKit
import SwiftUI
import Testing
@testable import ClickBait

/// Settings → Permissions lists everything macOS may ask about (user's ask, 2026-12-25).
@MainActor
struct PermissionTests {
    @Test func everyUsageDescriptionIsListed() throws {
        let kinds: [String: PermissionKind] = [
            "NSMicrophoneUsageDescription": .microphone, "NSCameraUsageDescription": .camera, "NSAudioCaptureUsageDescription": .appSound,
            "NSBluetoothAlwaysUsageDescription": .bluetooth, "NSAppleEventsUsageDescription": .automation, "NSPhotoLibraryUsageDescription": .photos,
            "NSRemindersFullAccessUsageDescription": .reminders, "NSRemindersUsageDescription": .reminders,
            "NSCalendarsFullAccessUsageDescription": .calendars, "NSLocalNetworkUsageDescription": .localNetwork,
        ]
        let asked = try #require(Bundle.main.infoDictionary).keys.filter { $0.hasSuffix("UsageDescription") }
        #expect(!asked.isEmpty)
        for key in asked { #expect(kinds[key] != nil, "\(key) has no row in Settings → Permissions") }
        let shown = PermissionKind.essential + PermissionKind.features + PermissionKind.untold
        #expect(shown.count == PermissionKind.allCases.count && Set(shown) == Set(PermissionKind.allCases))
        #expect(PermissionKind.allCases.allSatisfy { $0.settingsURL != nil })
    }

    @Test func onlyWhatMacOSReportsHasASwitch() {
        let permissions = PermissionsManager()
        for kind in PermissionKind.allCases {
            #expect((permissions.status(of: kind) == .unknown) == PermissionKind.untold.contains(kind), "\(kind)")
        }
    }

    /// The whole page, to look at (ClickBaitTests-notch/permissions.png), and the voices' (voice.png).
    @Test(arguments: [SettingsPage.permissions, .voice]) func thePageDraws(page: SettingsPage) async throws {
        let settings = AppSettings()
        let view = SettingsView(settings: settings, speech: SpeechModelManager(settings: settings), speaker: Speaker(settings: settings), searxng: SearXNGStatus(fetcher: settings.web),
                                permissions: PermissionsManager(), startPage: page, returnLabel: "Home", onBack: {}, onCollapse: {})
        let host = NSHostingView(rootView: view.frame(width: 860, height: 1150).background(Color.white).environment(\.colorScheme, .light))
        host.frame = CGRect(x: 0, y: 0, width: 860, height: 1150)
        let window = NSWindow(contentRect: CGRect(x: -20000, y: -20000, width: 860, height: 1150), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.appearance = NSAppearance(named: .aqua)
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        try await Task.sleep(for: .seconds(0.5))
        host.layoutSubtreeIfNeeded()
        let folder = FileManager.default.temporaryDirectory.appending(path: "ClickBaitTests-notch")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try #require(host.sharpRep()).representation(using: .png, properties: [:])?.write(to: folder.appending(path: "\(page.rawValue).png"))
    }
}
