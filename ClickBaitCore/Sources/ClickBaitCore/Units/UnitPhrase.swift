import Foundation

/// What's typed into Units: "5 ft to cm", "$20 in eur", "12*3 kg", "5 ft 11 in cm", or just a number.
public struct UnitPhrase: Equatable, Sendable {
    public let value: Double
    /// Nil when it doesn't say.
    public var from: MeasureUnit?
    public var to: MeasureUnit?

    static let longest = 80
    private static let joins: Set<String> = ["to", "in", "as", "into", "=", "->", "→"]

    public init?(_ typed: String, locale: Locale = .current) {
        var text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= Self.longest else { return nil }
        // Money's sign goes before its number.
        var sign: MeasureUnit?
        if let found = text.firstMatch(of: /^(?:[A-Za-z]{1,2})?[$€£¥₹₩฿₱₺₪]/) {
            sign = MeasureUnit.meant(by: String(found.output), locale: locale).first { $0.kind == .currency }
            guard sign != nil else { return nil }
            text.removeSubrange(found.range)
        }
        // A height: feet, then inches.
        let feet = /^\s*(\d+)\s*(?:ft|feet|foot|'|′)\s*(\d+(?:\.\d+)?)\s*(?:inches|inch|in\b|"|″)?/.ignoresCase()
        if sign == nil, let found = text.firstMatch(of: feet), let whole = Double(found.output.1), let inches = Double(found.output.2) {
            (value, text) = (whole + inches / 12, "ft " + text[found.range.upperBound...])
        } else {
            let end = Self.sumEnd(text)
            guard let sum = Sum.value(of: String(text[..<end]), decimal: locale.decimalSeparator ?? ".") else { return nil }
            (value, text) = (sum, String(text[end...]))
        }
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        if words.isEmpty { from = sign; return }
        func units(_ part: ArraySlice<String>) -> [MeasureUnit] { MeasureUnit.meant(by: part.joined(separator: " "), locale: locale) }
        if sign == nil, let only = units(words[...]).first { from = only; return }
        // Split at a joining word, or straight between two units.
        for bare in [false, true] {
            for at in words.indices where bare ? at > 0 : Self.joins.contains(words[at].lowercased()) {
                let left = words[..<at], targets = units(words[(bare ? at : at + 1)...])
                if left.isEmpty {
                    guard let target = targets.first(where: { sign == nil || $0.kind == .currency }) else { continue }
                    (from, to) = (sign, target)
                    return
                }
                guard sign == nil else { continue }
                for source in units(left) {
                    if let target = targets.first(where: { $0.kind == source.kind }) { (from, to) = (source, target); return }
                }
            }
        }
        return nil
    }

    /// Where the sum stops and the words begin; an x between numbers multiplies.
    private static func sumEnd(_ text: String) -> String.Index {
        var index = text.startIndex
        while index < text.endIndex {
            let letter = text[index]
            let times = (letter == "x" || letter == "X") && text[text.index(after: index)...].first { $0 != " " }?.isNumber == true
            guard times || letter == " " || letter.isASCII && letter.isNumber || ".,+-*/×÷()".contains(letter) else { break }
            // "->" joins two units, it takes nothing away.
            if letter == "-", text[text.index(after: index)...].first == ">" { break }
            index = text.index(after: index)
        }
        return index
    }
}

/// A sum with + − × ÷ and brackets, worked out here: typed text never reaches an evaluator that could do more.
private struct Sum {
    private var left: Substring
    private let decimal: String

    static func value(of text: String, decimal: String) -> Double? {
        var sum = Sum(left: text.replacing("×", with: "*").replacing("÷", with: "/").replacing("x", with: "*").replacing("X", with: "*").filter { $0 != " " }[...], decimal: decimal)
        guard let value = sum.added(), sum.left.isEmpty, value.isFinite else { return nil }
        return value
    }

    private mutating func take(_ letters: String) -> Character? {
        guard let first = left.first, letters.contains(first) else { return nil }
        return left.removeFirst()
    }

    private mutating func added() -> Double? {
        guard var total = multiplied() else { return nil }
        while let sign = take("+-") {
            guard let next = multiplied() else { return nil }
            total += sign == "+" ? next : -next
        }
        return total
    }

    private mutating func multiplied() -> Double? {
        guard var total = one() else { return nil }
        while let sign = take("*/") {
            guard let next = one() else { return nil }
            total = sign == "*" ? total * next : total / next
        }
        return total
    }

    private mutating func one() -> Double? {
        if let sign = take("+-") { return one().map { sign == "-" ? -$0 : $0 } }
        if take("(") != nil {
            let inside = added()
            return take(")") == nil ? nil : inside
        }
        let digits = left.prefix { $0.isNumber || $0 == "." || $0 == "," }
        left.removeFirst(digits.count)
        return Self.number(String(digits), decimal: decimal)
    }

    /// "1,000.5" or "1.000,5", as the region writes it; nil for one that could be either gone wrong.
    private static func number(_ text: String, decimal: String) -> Double? {
        let point: Character = decimal == "," ? "," : ".", group: Character = decimal == "," ? "." : ","
        let halves = text.split(separator: point, omittingEmptySubsequences: false)
        guard halves.count <= 2, halves.count < 2 || !halves[1].contains(group) else { return nil }
        let groups = halves[0].split(separator: group, omittingEmptySubsequences: false)
        if groups.count > 1, groups.last?.count != 3 {
            // A point typed where commas are used, "1.5", is still a point.
            return group == "." && groups.count == 2 && halves.count == 1 ? Double(text) : nil
        }
        return Double(groups.joined() + (halves.count == 2 ? "." + halves[1] : ""))
    }
}
