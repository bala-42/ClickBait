import ClickBaitCore
import Foundation
import IOKit

/// The Mac's temperatures (user's ask, 2026-12-26), from the sensors its own controller (AppleSMC)
/// reports, read without administrator rights. Which sensors there are differs by chip, so they're
/// found once by name: Tp and Te the CPU's cores, Tg the GPU, TB the battery, TH the SSD.
/// shortcut: M3's performance cores are named Tf like its GPU's and are left out; sort them by key if it matters.
actor MacTemperatures {
    static let shared = MacTemperatures()

    struct Reading: Equatable { var cpu: Double?, gpu: Double?, battery: Double?, disk: Double? }

    /// In the Mac's own unit.
    static func words(_ celsius: Double) -> String {
        HealthFormat.temperature(celsius, fahrenheit: UnitTemperature(forLocale: .current) == .fahrenheit)
    }

    /// The controller's own request layout: 80 bytes.
    private struct Request {
        var key: UInt32 = 0
        var version: (UInt32, UInt16) = (0, 0)
        var limits: (UInt16, UInt16, UInt32, UInt32, UInt32) = (0, 0, 0, 0, 0)
        var size: UInt32 = 0
        var type: UInt32 = 0
        var attributes: UInt32 = 0
        var result: UInt8 = 0
        var status: UInt8 = 0
        var command: UInt8 = 0
        var index: UInt32 = 0
        var bytes: (UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32) = (0, 0, 0, 0, 0, 0, 0, 0)
    }

    private var connection: io_connect_t = 0
    private var sensors: [String: [UInt32]]?

    func read() -> Reading {
        let sensors = self.sensors ?? find()
        self.sensors = sensors
        func typical(_ names: String...) -> Double? {
            HealthFormat.typicalTemperature(names.flatMap { sensors[$0] ?? [] }.compactMap(value))
        }
        return Reading(cpu: typical("Tp", "Te"), gpu: typical("Tg"), battery: typical("TB"), disk: typical("TH"))
    }

    private func find() -> [String: [UInt32]] {
        guard MemoryLayout<Request>.stride == 80 else { return [:] }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return [:] }
        defer { IOObjectRelease(service) }
        guard IOServiceOpen(service, mach_task_self_, 0, &connection) == KERN_SUCCESS,
              let count = ask(Request(key: Self.code("#KEY"), size: 4, command: 5))?.bytes.0.byteSwapped, count < 20_000 else { return [:] }
        let wanted: Set<String> = ["Tp", "Te", "Tg", "TB", "TH"]
        var found: [String: [UInt32]] = [:]
        for index in 0..<count {
            guard let key = ask(Request(command: 8, index: index))?.key else { continue }
            let group = String(decoding: [UInt8(key >> 24 & 0xFF), UInt8(key >> 16 & 0xFF)], as: UTF8.self)
            guard wanted.contains(group), let info = ask(Request(key: key, command: 9)), info.type == Self.code("flt "), info.size == 4 else { continue }
            found[group, default: []].append(key)
        }
        return found
    }

    private func value(_ key: UInt32) -> Double? {
        ask(Request(key: key, size: 4, command: 5)).map { Double(Float(bitPattern: $0.bytes.0)) }
    }

    private func ask(_ request: Request) -> Request? {
        var request = request, answer = Request(), size = MemoryLayout<Request>.stride
        guard IOConnectCallStructMethod(connection, 2, &request, size, &answer, &size) == KERN_SUCCESS, answer.result == 0 else { return nil }
        return answer
    }

    private static func code(_ name: String) -> UInt32 { name.utf8.reduce(0) { $0 << 8 | UInt32($1) } }
}
