import Foundation

/// How a Mac talks to a monitor down its cable (DDC/CI, a VESA standard): what to send for its
/// brightness and input, and what its answers mean (user's ask, 2026-12-30).
public enum MonitorLink {
    public enum Control: UInt8, Sendable { case brightness = 0x10, input = 0x60 }

    // MARK: Its bar

    /// A monitor's backlight at 0 is still bright (user's report, 2026-12-30: "zero means almost no light"),
    /// so the top half of its bar is the whole backlight, and the bottom half darkens the picture on top of that.
    public static func split(_ level: Double) -> (backlight: Double, picture: Double) {
        let level = min(1, max(0, level))
        return (max(0, level * 2 - 1), level >= 0.5 ? 1 : darkest + (1 - darkest) * level * 2)
    }

    public static func level(backlight: Double, picture: Double) -> Double {
        picture < 1 ? max(0, (picture - darkest) / (1 - darkest) / 2) : 0.5 + min(1, max(0, backlight)) / 2
    }

    /// The picture at 0: about 1% of its light, just enough to find the bar again.
    public static let darkest = 0.12

    // MARK: Asking. Every packet ends with the rest of it, and both addresses, XORed.

    public static func ask(_ control: Control) -> [UInt8] { sealed([0x82, 0x01, control.rawValue]) }
    public static func set(_ control: Control, to value: UInt16) -> [UInt8] {
        sealed([0x84, 0x03, control.rawValue, UInt8(value >> 8), UInt8(value & 0xFF)])
    }
    /// The next piece of the text that lists what it can do.
    public static func askAbilities(from offset: Int) -> [UInt8] { sealed([0x83, 0xF3, UInt8((offset >> 8) & 0xFF), UInt8(offset & 0xFF)]) }

    private static func sealed(_ bytes: [UInt8]) -> [UInt8] { bytes + [bytes.reduce(0x6E ^ 0x51, ^)] }

    // MARK: Answers

    /// Where the control is now and the most it goes to; nil for a garbled answer or one to something else.
    public static func value(in reply: [UInt8], of control: Control) -> (now: Int, most: Int)? {
        guard reply.count >= 11, reply[2] == 0x02, reply[3] == 0, reply[4] == control.rawValue, reply[..<11].reduce(0x50, ^) == 0 else { return nil }
        return (Int(reply[8]) << 8 | Int(reply[9]), Int(reply[6]) << 8 | Int(reply[7]))
    }

    /// One piece of its abilities; empty at the end, nil when garbled.
    public static func abilities(in reply: [UInt8]) -> String? {
        guard reply.count > 5, reply[1] & 0x80 != 0, reply[2] == 0xE3 else { return nil }
        let length = Int(reply[1] & 0x7F), end = 2 + length
        guard length >= 3, end < reply.count, reply[...end].reduce(0x50, ^) == 0 else { return nil }
        return String(decoding: reply[5..<end], as: UTF8.self)
    }

    /// The inputs it says it has: "60(11 12 0F)" or "60(11120F)" in its abilities.
    public static func inputs(in abilities: String) -> [UInt8] {
        guard let list = abilities.firstMatch(of: /(?:^|[^0-9A-Fa-f])60\s*\(([0-9A-Fa-f\s]*)\)/) else { return [] }
        let digits = Array(list.1.filter { !$0.isWhitespace })
        return stride(from: 0, to: digits.count - 1, by: 2).compactMap { UInt8(String(digits[$0...$0 + 1]), radix: 16) }
    }

    public static func inputName(_ input: UInt8) -> String {
        switch input {
        case 0x01: "VGA 1"
        case 0x02: "VGA 2"
        case 0x03: "DVI 1"
        case 0x04: "DVI 2"
        case 0x0F: "DisplayPort 1"
        case 0x10: "DisplayPort 2"
        case 0x11: "HDMI 1"
        case 0x12: "HDMI 2"
        case 0x1B: "USB-C"
        default: "Input \(input)"
        }
    }

    /// Who made it and which one it is, to tell which cable goes to which screen.
    public struct Identity: Equatable, Sendable {
        public let vendor: UInt32, model: UInt32, serial: UInt32
        public init(vendor: UInt32, model: UInt32, serial: UInt32) { (self.vendor, self.model, self.serial) = (vendor, model, serial) }
        /// From the start of its EDID.
        public init?(edid: [UInt8]) {
            guard edid.count >= 16 else { return nil }
            self.init(vendor: UInt32(edid[8]) << 8 | UInt32(edid[9]), model: UInt32(edid[11]) << 8 | UInt32(edid[10]),
                      serial: (12...15).reversed().reduce(0) { $0 << 8 | UInt32(edid[$1]) })
        }
    }
}
