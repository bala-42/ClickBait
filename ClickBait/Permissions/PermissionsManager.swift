import AppKit
import AVFoundation
import ApplicationServices
import CoreBluetooth
import CoreGraphics
import EventKit
import Observation
import Photos

/// Everything macOS may ask the user about for Deckhand, as Settings → Permissions lists it: a new
/// `NS…UsageDescription` in project.yml needs its case here (`PermissionTests`).
enum PermissionKind: CaseIterable, Identifiable {
    case microphone, screenRecording, accessibility
    case camera, calendars, reminders, photos, bluetooth
    // macOS doesn't tell an app whether these are on.
    case automation, appSound, files, appManagement, localNetwork

    /// What asking and pointing need; the rest are for single features.
    static let essential: [Self] = [.microphone, .screenRecording, .accessibility]
    /// Asked by macOS at first use, and never known here.
    static let untold: [Self] = [.automation, .appSound, .files, .appManagement, .localNetwork]
    static let features = allCases.filter { !essential.contains($0) && !untold.contains($0) }

    var id: Self { self }

    var title: String {
        switch self {
        case .microphone: "Microphone"
        case .camera: "Camera"
        case .screenRecording: "Screen Recording"
        case .accessibility: "Accessibility"
        case .calendars: "Calendars"
        case .reminders: "Reminders"
        case .photos: "Photos"
        case .bluetooth: "Bluetooth"
        case .automation: "Controlling other apps"
        case .appSound: "App sound"
        case .files: "Files and folders"
        case .appManagement: "App management"
        case .localNetwork: "Local network"
        }
    }

    var reason: String {
        switch self {
        case .microphone:
            "Lets Deckhand hear your question while you hold Control+Option."
        case .camera:
            "The mirror and photo booth in Studio. Photos are kept only if you save them."
        case .screenRecording:
            "Lets Deckhand see the screen you're asking about. Screenshots never leave your Mac."
        case .accessibility:
            "Lets Deckhand notice the hotkey in any app and aim the pointer at real buttons."
        case .calendars: "Your events in Home's calendar, and the morning greeting."
        case .reminders: "Adds reminders when you ask, and shows what's due today."
        case .photos: "Finds pictures in your Photos library, with that search on."
        case .bluetooth: "Your devices and their batteries in Toolbox."
        case .automation: "Music, Spotify, Finder, Notes, Terminal and your browser, each asked for on its own."
        case .appSound: "Sets each app's volume in the mixer. Nothing is recorded."
        case .files: "Desktop, Documents and Downloads, for finding and tidying files."
        case .appManagement: "Moves an app to the Trash when you uninstall it from Toolbox."
        case .localNetwork: "Sends files to your other Macs running Deckhand."
        }
    }

    var symbolName: String {
        switch self {
        case .microphone: "mic.fill"
        case .camera: "camera.fill"
        case .screenRecording: "rectangle.dashed.badge.record"
        case .accessibility: "accessibility"
        case .calendars: "calendar"
        case .reminders: "checklist"
        case .photos: "photo.on.rectangle"
        case .bluetooth: "headphones"
        case .automation: "gearshape.2"
        case .appSound: "speaker.wave.2.fill"
        case .files: "folder.fill"
        case .appManagement: "square.grid.2x2.fill"
        case .localNetwork: "network"
        }
    }

    var settingsURL: URL? {
        let anchor = switch self {
        case .microphone: "Privacy_Microphone"
        case .camera: "Privacy_Camera"
        case .screenRecording: "Privacy_ScreenCapture"
        case .accessibility: "Privacy_Accessibility"
        case .calendars: "Privacy_Calendars"
        case .reminders: "Privacy_Reminders"
        case .photos: "Privacy_Photos"
        case .bluetooth: "Privacy_Bluetooth"
        case .automation: "Privacy_Automation"
        case .appSound: "Privacy_AudioCapture"
        case .files: "Privacy_FilesAndFolders"
        case .appManagement: "Privacy_AppBundles"
        case .localNetwork: "Privacy_LocalNetwork"
        }
        return URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)")
    }
}

enum PermissionStatus: Equatable {
    case granted
    case notDetermined
    case denied
    /// macOS won't say.
    case unknown
}

/// Tracks what macOS allows Deckhand. It sends no notifications for these, so status is polled
/// while someone is watching.
@MainActor
@Observable
final class PermissionsManager {
    private(set) var statuses: [PermissionKind: PermissionStatus] = [:]

    @ObservationIgnored private var pollTask: Task<Void, Never>?

    init() {
        refresh()
    }

    var allGranted: Bool {
        PermissionKind.essential
            .allSatisfy { status(of: $0) == .granted }
    }

    func status(of kind: PermissionKind) -> PermissionStatus {
        statuses[kind] ?? .notDetermined
    }

    func refresh() { set(Self.current()) }

    /// The same without holding up the main thread, for while something moves.
    func refreshInBackground() async { set(await Task.detached { Self.current() }.value) }

    private func set(_ updated: [PermissionKind: PermissionStatus]) {
        if updated != statuses { statuses = updated }
    }

    nonisolated private static func current() -> [PermissionKind: PermissionStatus] {
        Dictionary(uniqueKeysWithValues: PermissionKind.allCases.map { ($0, currentStatus(of: $0)) })
    }

    func startPolling() {
        guard pollTask == nil else { return }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.refresh()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    /// Shows the system prompt where macOS still allows one; otherwise opens the
    /// matching System Settings pane.
    func request(_ kind: PermissionKind) {
        switch kind {
        case .microphone, .camera, .calendars, .reminders, .photos, .bluetooth:
            guard status(of: kind) == .notDetermined else { return openSettings(for: kind) }
            Task {
                switch kind {
                case .microphone: _ = await AVCaptureDevice.requestAccess(for: .audio)
                case .camera: _ = await AVCaptureDevice.requestAccess(for: .video)
                case .calendars: _ = try? await EKEventStore().requestFullAccessToEvents()
                case .reminders: _ = try? await EKEventStore().requestFullAccessToReminders()
                case .photos: _ = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
                default: BluetoothDevices.shared.ask()
                }
                refresh()
            }
        case .automation, .appSound, .files, .appManagement, .localNetwork:
            openSettings(for: kind)
        case .screenRecording:
            // Shows the prompt once and adds ClickBait to the list; later calls do nothing.
            if !CGRequestScreenCaptureAccess() {
                openSettings(for: kind)
            }
        case .accessibility:
            // The key is spelled out because the kAXTrustedCheckOptionPrompt global
            // isn't concurrency-safe under Swift 6.
            let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
            if !AXIsProcessTrustedWithOptions(options) {
                openSettings(for: kind)
            }
        }
        refresh()
    }

    /// Forgets ClickBait's own entry, then asks again. After an update macOS can keep the old
    /// copy's switch on in System Settings while refusing this one.
    func startOver(_ kind: PermissionKind) {
        forget(kind)
        request(kind)
    }

    /// A new build that's refused what an older one was allowed: the old build's dead entries go,
    /// so System Settings doesn't show Deckhand switched on while macOS refuses it.
    func forgetOldBuild() {
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil, let build = Self.build else { return }
        let key = "permissions.build", last = UserDefaults.standard.string(forKey: key)
        guard last != build else { return }
        UserDefaults.standard.set(build, forKey: key)
        for kind in [PermissionKind.screenRecording, .accessibility] where status(of: kind) != .granted { forget(kind) }
    }

    /// This build's signature hash: what macOS ties a locally signed app's permissions to.
    private static var build: String? {
        var code: SecCode?, file: SecStaticCode?, info: CFDictionary?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code, SecCodeCopyStaticCode(code, [], &file) == errSecSuccess, let file,
              SecCodeCopySigningInformation(file, [], &info) == errSecSuccess else { return nil }
        return ((info as? [CFString: Any])?[kSecCodeInfoUnique] as? Data)?.map { String(format: "%02x", $0) }.joined()
    }

    private func forget(_ kind: PermissionKind) {
        guard let service = kind.tccService, let bundleID = Bundle.main.bundleIdentifier else { return }
        let reset = Process()
        reset.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        reset.arguments = ["reset", service, bundleID]
        do {
            try reset.run()
            reset.waitUntilExit()
        } catch {
            Log.app.error("Permission reset failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Screen Recording and Accessibility are lists to switch ClickBait on in: the pane opens
    /// with `PermissionGuide`'s card beside it. The others just open their pane.
    func openSettings(for kind: PermissionKind) {
        switch kind {
        case .screenRecording, .accessibility:
            PermissionGuide.shared.guide(kind) { Self.currentStatus(of: kind) == .granted }
        default:
            guard let url = kind.settingsURL else { return }
            NSWorkspace.shared.open(url)
        }
    }

    nonisolated private static func currentStatus(of kind: PermissionKind) -> PermissionStatus {
        switch kind {
        case .microphone:
            switch AVCaptureDevice.authorizationStatus(for: .audio) {
            case .authorized: .granted
            case .notDetermined: .notDetermined
            default: .denied
            }
        case .camera:
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .authorized: .granted
            case .notDetermined: .notDetermined
            default: .denied
            }
        case .screenRecording:
            CGPreflightScreenCaptureAccess() ? .granted : .denied
        case .accessibility:
            AXIsProcessTrusted() ? .granted : .denied
        case .calendars: eventStatus(.event)
        case .reminders: eventStatus(.reminder)
        case .photos:
            switch PHPhotoLibrary.authorizationStatus(for: .readWrite) {
            case .authorized, .limited: .granted
            case .notDetermined: .notDetermined
            default: .denied
            }
        case .bluetooth:
            switch CBManager.authorization {
            case .allowedAlways: .granted
            case .notDetermined: .notDetermined
            default: .denied
            }
        case .automation, .appSound, .files, .appManagement, .localNetwork: .unknown
        }
    }

    nonisolated private static func eventStatus(_ type: EKEntityType) -> PermissionStatus {
        switch EKEventStore.authorizationStatus(for: type) {
        case .fullAccess: .granted
        case .notDetermined: .notDetermined
        default: .denied
        }
    }
}

private extension PermissionKind {
    /// `tccutil`'s name for the two that are switched on in a list.
    var tccService: String? {
        switch self {
        case .accessibility: "Accessibility"
        case .screenRecording: "ScreenCapture"
        default: nil
        }
    }
}
