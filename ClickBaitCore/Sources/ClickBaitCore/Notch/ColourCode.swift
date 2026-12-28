import Foundation

/// A copied colour, "#F49DBB" or "#ABC", and the other ways to write it.
public struct ColourCode: Equatable, Sendable {
    public let value: UInt32

    /// Only a hex code on its own, with its #: six letters alone could be anything.
    public init?(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.first == "#" else { return nil }
        var digits = String(text.dropFirst())
        guard digits.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return nil }
        if digits.count == 3 { digits = digits.map { "\($0)\($0)" }.joined() }
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
        self.value = value
    }

    private var parts: [Int] { [16, 8, 0].map { Int((value >> $0) & 0xFF) } }

    public var hex: String { String(format: "#%06X", value) }

    public var rgb: String { parts.map(String.init).joined(separator: ", ") }

    public var hsl: String {
        let part = parts.map { Double($0) / 255 }
        let (r, g, b) = (part[0], part[1], part[2]), high = max(r, g, b), low = min(r, g, b), span = high - low, light = (high + low) / 2
        guard span > 0 else { return "0°, 0%, \(Self.percent(light))" }
        let turn = high == r ? (g - b) / span : high == g ? (b - r) / span + 2 : (r - g) / span + 4
        let hue = Int((turn * 60).rounded())
        return "\((hue + 360) % 360)°, \(Self.percent(span / (1 - abs(2 * light - 1)))), \(Self.percent(light))"
    }

    /// The plain sum: a printer's own profile differs a little.
    public var cmyk: String {
        let part = parts.map { Double($0) / 255 }, most = part.max() ?? 0
        return (part.map { most == 0 ? 0 : (most - $0) / most } + [1 - most]).map { Self.whole($0) }.joined(separator: ", ")
    }

    private static func whole(_ part: Double) -> String { "\(Int((part * 100).rounded()))" }
    private static func percent(_ part: Double) -> String { whole(part) + "%" }
}
