import CoreBluetooth
import CoreWLAN
import IOBluetooth
import IOKit.ps
import Observation
import SwiftUI

/// Devices, a tool in Toolbox (user's ask, 2026-12-25; adapted, see
/// THIRD_PARTY_NOTICES.md): this Mac's paired Bluetooth devices, their batteries, and connecting
/// them. Read only while its card is open.
struct BluetoothDevice: Identifiable, Equatable {
    let id: String
    let name: String
    let symbol: String
    /// It has a Disconnect: not a keyboard, mouse or trackpad, which the Mac may be used with.
    let mayDisconnect: Bool
    var connected: Bool
    var battery: [(part: String, level: Int)] = []

    static func == (a: Self, b: Self) -> Bool {
        a.id == b.id && a.name == b.name && a.connected == b.connected && a.battery.map(\.part) == b.battery.map(\.part) && a.battery.map(\.level) == b.battery.map(\.level)
    }

    /// "L 80% · R 75% · Case 60%", or "80%".
    var charge: String { battery.map { $0.part.isEmpty ? "\($0.level)%" : "\($0.part) \($0.level)%" }.joined(separator: " · ") }

    /// Its icon, and whether it's for typing or pointing, from its name, then its class.
    static func look(name: String, major: UInt32) -> (symbol: String, input: Bool) {
        let name = name.lowercased()
        let known: [(String, String, Bool)] = [
            ("airpods max", "airpodsmax", false), ("airpods pro", "airpodspro", false), ("airpods", "airpods", false), ("beats", "beats.headphones", false),
            ("keyboard", "keyboard", true), ("trackpad", "rectangle.and.hand.point.up.left", true), ("mouse", "computermouse", true),
            ("controller", "gamecontroller", false), ("dualsense", "gamecontroller", false), ("xbox", "gamecontroller", false),
        ]
        if let match = known.first(where: { name.contains($0.0) }) { return (match.1, match.2) }
        if major == UInt32(kBluetoothDeviceClassMajorAudio) { return ("headphones", false) }
        if major == UInt32(kBluetoothDeviceClassMajorPeripheral) { return ("computermouse", true) }
        return ("dot.radiowaves.left.and.right", false)
    }
}

@MainActor @Observable
final class BluetoothDevices: NSObject, CBCentralManagerDelegate {
    static let shared = BluetoothDevices()
    private(set) var devices: [BluetoothDevice] = []
    private(set) var access = CBManager.authorization
    /// Being connected now, by address.
    private(set) var connecting: String?
    @ObservationIgnored private var asker: CBCentralManager?

    /// Through CoreBluetooth: IOBluetooth would freeze the app until the question is answered.
    func ask() { asker = CBCentralManager(delegate: self, queue: .main, options: [CBCentralManagerOptionShowPowerAlertKey: false]) }

    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        Task { @MainActor in
            access = CBManager.authorization
            if access != .notDetermined { asker = nil }
            refresh()
        }
    }

    func refresh() {
        access = CBManager.authorization
        guard access == .allowedAlways else { return }
        let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []
        let accessories = Self.accessories()
        let list = paired.compactMap { device -> BluetoothDevice? in
            guard let name = device.name, let id = device.addressString else { return nil }
            let look = BluetoothDevice.look(name: name, major: device.deviceClassMajor), connected = device.isConnected()
            return BluetoothDevice(id: id, name: name, symbol: look.symbol, mayDisconnect: !look.input, connected: connected,
                                   battery: connected ? Self.battery(of: device, or: accessories[name]) : [])
        }
        .sorted { ($0.connected ? 0 : 1, $0.name) < ($1.connected ? 0 : 1, $1.name) }
        if list != devices { devices = list }
    }

    /// shortcut: IOBluetooth's battery keys are undocumented; if macOS drops them no level shows.
    /// `other`: from the accessories' list, for a mouse or keyboard, which these say nothing of.
    private static func battery(of device: IOBluetoothDevice, or other: Int?) -> [(part: String, level: Int)] {
        func level(_ key: String) -> Int? {
            guard device.responds(to: NSSelectorFromString(key)), let level = (device.value(forKey: key) as? NSNumber)?.intValue, (1...100).contains(level) else { return nil }
            return level
        }
        let parts = [("L", "batteryPercentLeft"), ("R", "batteryPercentRight"), ("Case", "batteryPercentCase")].compactMap { part, key in level(key).map { (part: part, level: $0) } }
        if !parts.isEmpty { return parts }
        return (level("batteryPercentSingle") ?? level("batteryPercentCombined") ?? other).map { [(part: "", level: $0)] } ?? []
    }

    /// Accessories' charge by name, as in macOS's own battery menu (an MX Master said nothing above; user's report, 2026-12-25).
    /// shortcut: the call isn't in the public headers; without it those devices show no level.
    static func accessories() -> [String: Int] {
        typealias Copy = @convention(c) (Int32) -> Unmanaged<CFTypeRef>?
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "IOPSCopyPowerSourcesByType"),
              let info = unsafeBitCast(symbol, to: Copy.self)(4)?.takeRetainedValue(),  // 4: accessories
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return [:] }
        return list.reduce(into: [:]) { found, source in
            guard let details = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  let name = details[kIOPSNameKey] as? String, let now = details[kIOPSCurrentCapacityKey] as? Int,
                  let most = details[kIOPSMaxCapacityKey] as? Int, most > 0 else { return }
            found[name] = now * 100 / most
        }
    }

    func toggle(_ device: BluetoothDevice) async {
        guard connecting == nil else { return }
        connecting = device.id
        let id = device.id, connect = !device.connected
        // It blocks until the device answers.
        let done = await Task.detached(priority: .userInitiated) {
            guard let device = IOBluetoothDevice(addressString: id) else { return false }
            return (connect ? device.openConnection() : device.closeConnection()) == kIOReturnSuccess
        }.value
        connecting = nil
        if !done { ToolHooks.say("couldn't \(connect ? "connect" : "disconnect") \(device.name)" + (connect ? ", is it on and near?" : "")) }
        try? await Task.sleep(for: .seconds(1))  // levels arrive a moment later
        refresh()
    }
}

/// This Mac's Wi-Fi as macOS tells it without Location, which only the network's name needs.
struct WiFiState: Equatable {
    var on = false
    /// In dBm, nil when not joined to a network.
    var signal: Int?
    /// Megabits a second.
    var speed = 0

    /// Nil without Wi-Fi hardware.
    static func read() -> WiFiState? {
        guard let interface = CWWiFiClient.shared().interface() else { return nil }
        let signal = interface.rssiValue()
        return WiFiState(on: interface.powerOn(), signal: signal == 0 ? nil : signal, speed: Int(interface.transmitRate()))
    }

    var words: String {
        guard on else { return "Off" }
        guard let signal else { return "On, not connected" }
        return "Connected · \(signal >= -60 ? "strong" : signal >= -70 ? "good" : "weak") signal" + (speed > 0 ? " · \(speed) Mbps" : "")
    }
}

struct DevicesPage: View {
    @Bindable var bluetooth = BluetoothDevices.shared
    @State var wifi: WiFiState?
    @State private var switching = false

    var body: some View {
        VStack(spacing: 12) {
            if let wifi { wifiRow(wifi) }
            devices.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .foregroundStyle(Paper.ink)
        .task {
            while !Task.isCancelled {
                bluetooth.refresh()
                await readWiFi()
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    /// Off the main thread: macOS can take a while to say.
    private func readWiFi() async {
        let now = await Task.detached { WiFiState.read() }.value
        if !switching, let now { wifi = now }
    }

    private func wifiRow(_ wifi: WiFiState) -> some View {
        HStack(spacing: 12) {
            Image(systemName: wifi.on ? "wifi" : "wifi.slash").font(.system(size: 22, weight: .medium)).frame(width: 30).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text("Wi-Fi").font(.system(size: 16, weight: .bold))
                Text(wifi.words).font(.system(size: 13)).monospacedDigit().foregroundStyle(Paper.soft)
            }
            .accessibilityElement(children: .combine)
            Spacer()
            // Connected, "Choose network…" read as if it wasn't (user's report, 2027-01-02).
            Button(wifi.signal == nil ? "Choose network…" : "Change network…") {
                if let page = URL(string: "x-apple.systempreferences:com.apple.wifi-settings-extension") { NSWorkspace.shared.open(page) }
            }
            .buttonStyle(PaperButtonStyle(compact: true))
            Button(switching ? "Wait…" : wifi.on ? "Turn off" : "Turn on") { turnWiFi(on: !wifi.on) }
                .buttonStyle(PaperButtonStyle(compact: true))
                .disabled(switching)
                .accessibilityLabel(wifi.on ? "Turn Wi-Fi off" : "Turn Wi-Fi on")
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .paperPanel(Color.white.opacity(0.6), corner: 14)
    }

    private func turnWiFi(on: Bool) {
        switching = true
        Task {
            do { try await ActionExecutor.run(.setWiFi(on)) } catch { ToolHooks.say(error.localizedDescription) }
            switching = false
            await readWiFi()
        }
    }

    private var devices: some View {
        Group {
            switch bluetooth.access {
            case .allowedAlways where bluetooth.devices.isEmpty:
                EmptyNote(symbol: "headphones", title: "No devices yet", words: "Bluetooth devices paired with this Mac show here.")
            case .allowedAlways:
                ScrollView { VStack(spacing: 4) { ForEach(bluetooth.devices) { row($0) } } }
            case .notDetermined:
                EmptyNote(symbol: "headphones", title: "Your Bluetooth devices", words: "See their batteries and connect them. macOS will ask you first.",
                          button: ("Show my devices", bluetooth.ask))
            default:
                EmptyNote(symbol: "headphones", title: "Bluetooth is off for Deckhand", words: "Allow it in System Settings, under Privacy & Security.",
                          button: ("Open Settings", {
                              if let page = PermissionKind.bluetooth.settingsURL { NSWorkspace.shared.open(page) }
                          }))
            }
        }
    }

    private func row(_ device: BluetoothDevice) -> some View {
        HStack(spacing: 8) {
            Image(systemName: device.symbol).font(.system(size: 15)).frame(width: 22)
            Text(device.name).font(.system(size: 13, weight: device.connected ? .semibold : .regular)).lineLimit(1)
            Spacer()
            Text(device.charge.isEmpty && device.connected ? "Connected" : device.charge).monospacedDigit().foregroundStyle(NotchPalette.secondary)
            if !device.connected || device.mayDisconnect {
                Button(bluetooth.connecting == device.id ? "Wait…" : device.connected ? "Disconnect" : "Connect") { Task { await bluetooth.toggle(device) } }
                    .buttonStyle(PaperButtonStyle(compact: true))
                    .disabled(bluetooth.connecting != nil)
            }
        }
        .toolRow()
    }
}
