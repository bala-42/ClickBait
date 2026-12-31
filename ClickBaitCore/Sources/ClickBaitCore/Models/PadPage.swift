import Foundation

/// What a page's first word makes of it ("math", "sum: groceries"), and what's written after its lines. The answers are never part
/// of the text: they follow it as it's typed.
public enum PadPage {
    public enum Kind: String, CaseIterable, Sendable { case math, list, sum, avg, count, code, timer }

    public static func kind(of text: String) -> Kind? {
        let first = text.prefix { !$0.isNewline }.trimmingCharacters(in: .whitespaces).lowercased()
        // The word alone or with a title; only a timer takes more: "math homework is due" is a note.
        return Kind.allCases.first { first == $0.rawValue || first.hasPrefix($0.rawValue + ":") || ($0 == .timer && timer(first) != nil) }
    }

    public enum Clock: Equatable, Sendable { case countdown(TimeInterval), pomodoro, stopwatch, pause, restart, stop }

    /// "timer" (a stopwatch), "timer 10 min", "timer 3.5", "timer 3:30", "timer 1 h", "timer 9am", "timer 21:15", "timer 5: tea",
    /// "timer: tea 4", "timer pomo", and "timer p", "r" or "s" for the one running.
    public static func timer(_ line: String, now: Date = Date(), calendar: Calendar = .current) -> Clock? {
        let words = line.lowercased().trimmingCharacters(in: .whitespaces)
        guard let match = words.wholeMatch(of: /timer\b(:?)\s*(.*)/) else { return nil }
        var rest = String(match.2)
        switch rest {
        case "": return match.1.isEmpty ? .stopwatch : nil
        case "p": return .pause
        case "r": return .restart
        case "s", "0": return .stop
        default: break
        }
        if rest.wholeMatch(of: /(?:.*\s)?pomo(?:doro)?/) != nil { return .pomodoro }
        if rest.hasSuffix("stopwatch") { return .stopwatch }
        if !match.1.isEmpty, let time = rest.firstMatch(of: /(?:^|\s)(\d[\d.:]*\s*[a-z]*)$/) { rest = String(time.1) }  // a name, then the time
        else if let name = rest.firstMatch(of: /:(?!\d).*$/) { rest = String(rest[..<name.range.lowerBound]) }  // the time, then a name
        rest = rest.trimmingCharacters(in: .whitespaces)
        if let day = rest.wholeMatch(of: /(\d{1,2})(?::([0-5]\d))?\s*(am|pm)/), let hour = Int(day.1), (1...12).contains(hour) {
            return until(hour % 12 + (day.3 == "pm" ? 12 : 0), day.2.flatMap { Int($0) } ?? 0, now, calendar)
        }
        if let pair = rest.wholeMatch(of: /(\d{1,3}):([0-5]\d)/), let first = Int(pair.1), let second = Int(pair.2) {
            // 3:30 is three and a half minutes; 21:15, two figures and an hour there is, a time of day.
            return pair.1.count == 2 && first < 24 ? until(first, second, now, calendar) : countdown(Double(first * 60 + second))
        }
        guard let length = rest.wholeMatch(of: /(\d{1,4}(?:\.\d+)?)\s*(h|hr|hrs|hour|hours|m|min|mins|minute|minutes|s|sec|secs|second|seconds)?/),
              let number = Double(length.1) else { return nil }
        let unit = length.2?.first
        return countdown(number * (unit == "h" ? 3600 : unit == "s" ? 1 : 60))
    }

    private static func countdown(_ seconds: TimeInterval) -> Clock? { (1...86400).contains(seconds) ? .countdown(seconds) : nil }

    private static func until(_ hour: Int, _ minute: Int, _ now: Date, _ calendar: Calendar) -> Clock? {
        calendar.nextDate(after: now, matching: DateComponents(hour: hour, minute: minute, second: 0), matchingPolicy: .nextTime).flatMap { countdown($0.timeIntervalSince(now)) }
    }

    /// By line, from 0: "= 48", or for `sum`, `avg` and `count` what the page comes to, after its first line.
    public static func answers(_ text: String, rates: ExchangeRates? = nil, locale: Locale = .current) -> [Int: String] {
        guard let kind = kind(of: text), [.math, .sum, .avg, .count].contains(kind) else { return [:] }
        let lines = text.components(separatedBy: "\n")
        let counted = lines.enumerated().dropFirst().filter { !$0.element.trimmingCharacters(in: .whitespaces).isEmpty && !isRemark($0.element) }
        if kind == .count {
            let words = counted.reduce(0) { $0 + $1.element.split(whereSeparator: \.isWhitespace).filter { $0.contains { $0.isLetter || $0.isNumber } }.count }
            let characters = counted.reduce(0) { $0 + $1.element.count }
            func many(_ number: Int, _ word: String) -> String { "\(number.formatted(.number.locale(locale))) \(word)\(number == 1 ? "" : "s")" }
            return [0: "\(many(counted.count, "line")) · \(many(words, "word")) · \(many(characters, "character"))"]
        }
        var written: [Int: String] = [:], sums = PadSums(rates: rates, locale: locale), numbers: [Double] = []
        for (index, line) in counted {
            let answer = sums.work(line)
            if let answer, answer.shown || kind == .math && answer.asked { written[index] = "= " + answer.words }
            if let answer, answer.asked { numbers.append(answer.value) } else { numbers += PadSums.numbers(in: line) }
        }
        guard kind != .math else { return written }
        guard !numbers.isEmpty else { return written }
        let total = numbers.reduce(0, +)
        written[0] = "= " + sums.words(kind == .sum ? total : total / Double(numbers.count))
        return written
    }

    /// The page with its answers, to copy or send somewhere.
    public static func written(_ text: String, rates: ExchangeRates? = nil, locale: Locale = .current) -> String {
        let answers = answers(text, rates: rates, locale: locale)
        guard !answers.isEmpty else { return text }
        return text.components(separatedBy: "\n").enumerated().map { index, line in
            guard let answer = answers[index] else { return line }
            let bare = line.trimmingCharacters(in: .whitespaces)
            return (bare.hasSuffix("=") ? String(bare.dropLast()).trimmingCharacters(in: .whitespaces) : bare) + " " + answer
        }.joined(separator: "\n")
    }

    static func isRemark(_ line: String) -> Bool { line.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
}

/// A maths page's lines, worked out from the top: `12 * 4 =`, `guests : 9`, `10 usd to jpy`, `ans`, `total =`.
struct PadSums {
    /// `adds`: into `total =`; inches and miles don't, money does.
    struct Answer: Equatable { let value: Double, words: String, asked: Bool, shown: Bool; var adds = true }

    let rates: ExchangeRates?, locale: Locale
    private(set) var names: [String: Double] = [:]
    private var last: Double?
    private var above: [Double] = []

    init(rates: ExchangeRates?, locale: Locale) { (self.rates, self.locale) = (rates, locale) }

    mutating func work(_ line: String) -> Answer? {
        var body = line.trimmingCharacters(in: .whitespaces).lowercased()
        let asked = body.hasSuffix("=")
        if asked { body = String(body.dropLast()).trimmingCharacters(in: .whitespaces) }
        if asked, body == "total" {
            let total = above.reduce(0, +)
            above = []
            last = total
            return Answer(value: total, words: words(total), asked: true, shown: true)
        }
        var name: String?
        if let colon = body.firstIndex(of: ":") {
            let before = body[..<colon].trimmingCharacters(in: .whitespaces)
            if before.contains(where: \.isLetter) {
                name = before
                body = body[body.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            }
        }
        let answer: Answer
        if let (value, unit) = converted(body) {
            answer = Answer(value: value, words: UnitMath.words(value, unit, locale: locale) + " " + unit.symbol, asked: asked, shown: true, adds: unit.kind == .currency)
        } else if let tokens = tokens(body), let value = try? Calculator.value(of: tokens, answer: last ?? 0) {
            // `guests : 9` says it all already; `rent : 900 * 2` doesn't.
            let plain = tokens.allSatisfy { if case .number = $0 { true } else { false } }
            answer = Answer(value: value, words: words(value), asked: asked, shown: asked || name != nil && !plain)
        } else { return nil }
        if let name { names[name] = answer.value }
        if answer.shown {
            last = answer.value
            if answer.adds { above.append(answer.value) }
        }
        return answer
    }

    /// Up to four places; more only for what would otherwise be nothing.
    func words(_ value: Double) -> String {
        let size = abs(value)
        guard size < 1e15, size == 0 || size >= 0.0001 else { return Calculator.words(value) }
        return value.formatted(.number.locale(locale).precision(.fractionLength(0...4)))
    }

    static func numbers(in line: String) -> [Double] {
        line.matches(of: /(?:^|[\s(+$€£¥₹:])(-?\d[\d,]*(?:\.\d+)?)/).compactMap { number(String($0.1)) }
    }

    /// "1,200" is twelve hundred, "1,5" one and a half.
    private static func number(_ digits: String) -> Double? {
        let digits = digits.hasSuffix(",") ? String(digits.dropLast()) : digits
        if digits.wholeMatch(of: /-?\d{1,3}(,\d{3})+(\.\d+)?/) != nil { return Double(digits.replacingOccurrences(of: ",", with: "")) }
        return Double(digits.replacingOccurrences(of: ",", with: "."))
    }

    private static let money: [Character: String] = ["$": "USD", "€": "EUR", "£": "GBP", "¥": "JPY", "₹": "INR"]

    private func converted(_ body: String) -> (Double, MeasureUnit)? {
        guard let parts = body.wholeMatch(of: /(.+)\s(?:to|in|into|as)\s+([^\d=]+)/) else { return nil }
        let targets = MeasureUnit.meant(by: String(parts.2), locale: locale)
        guard !targets.isEmpty else { return nil }
        let left = String(parts.1).trimmingCharacters(in: .whitespaces)
        var amount = left, sources: [MeasureUnit] = []
        if let symbol = left.first(where: { Self.money[$0] != nil }), let code = Self.money[symbol] {
            sources = MeasureUnit.meant(by: code, locale: locale)
        } else if let split = left.wholeMatch(of: /(.*[\d)%])\s*([^\d\s)%.,][^\d]*)/) {
            let unit = String(split.2).trimmingCharacters(in: .whitespaces)
            amount = String(split.1)
            sources = MeasureUnit.meant(by: ["\"": "in", "'": "ft"][unit] ?? unit, locale: locale)
        }
        guard let tokens = tokens(amount), let value = try? Calculator.value(of: tokens, answer: last ?? 0) else { return nil }
        for source in sources {
            for target in targets { if let result = UnitMath.convert(value, from: source, to: target, rates: rates) { return (result, target) } }
        }
        return nil
    }

    /// A sum among words: the words fall away. Nil when what's left isn't one sum ("3 apples 4 pears").
    private func tokens(_ body: String) -> [Calculator.Token]? {
        let text = Array(body), named = names.keys.sorted { $0.count > $1.count }
        var found: [Calculator.Token] = [], at = 0, closes = false, operands = 0
        func isOperand(_ token: Calculator.Token?) -> Bool {
            switch token {
            case .number, .pi, .answer, .close, .percent, .square, .cubed, .factorial: true
            default: false
            }
        }
        func operand(_ token: Calculator.Token) -> Bool {
            guard !isOperand(found.last) else { return false }
            found.append(token)
            operands += 1
            if closes { found.append(.close); closes = false }
            return true
        }
        func isWord(_ index: Int) -> Bool { text.indices.contains(index) && (text[index].isLetter || text[index] == "_") }
        scan: while at < text.count {
            let character = text[at]
            if !isWord(at - 1), let name = named.first(where: { text[at...].starts(with: $0) && !isWord(at + $0.count) }) {
                guard operand(.number(names[name] ?? 0)) else { return nil }
                at += name.count
                continue
            }
            if character.isASCII, character.isNumber || character == "." && at + 1 < text.count && text[at + 1].isNumber {
                let digits = String(text[at...].prefix { $0.isASCII && $0.isNumber || $0 == "." || $0 == "," })
                let trimmed = digits.trimmingCharacters(in: CharacterSet(charactersIn: ","))
                guard let value = Self.number(trimmed.hasSuffix(".") ? String(trimmed.dropLast()) : trimmed), operand(.number(value)) else { return nil }
                at += digits.count
                continue
            }
            if isWord(at) {
                let word = String(text[at...].prefix { $0.isLetter || $0 == "_" })
                at += word.count
                switch word {
                case "x" where isOperand(found.last): found.append(.times)
                case "of" where found.last == .percent: found.append(.times)
                case "ans": guard last != nil, operand(.answer) else { return nil }
                case "log" where text[at...].starts(with: "2("): found.append(.function(.log2)); at += 2
                case "pi": guard operand(.pi) else { return nil }
                case "sqrt", "sin", "cos", "tan", "ln", "log", "ceil", "floor":
                    guard let function = Calculator.Function(rawValue: word == "sqrt" ? "√" : word) else { return nil }
                    found.append(.function(function))
                    if at < text.count, text[at] == "(" { at += 1 } else { closes = true }
                default: break  // "9 guests", "10 usd"
                }
                continue
            }
            at += 1
            switch character {
            case "+": found.append(.plus)
            case "-", "−", "–":
                if isWord(at - 2), isWord(at) { continue scan }  // "follow-up"
                found.append(.minus)
            case "*" where at < text.count && text[at] == "*": found.append(.power); at += 1
            case "*", "×": found.append(.times)
            case "/", "÷": found.append(.divide)
            case "^": found.append(.power)
            case "(": found.append(.open)
            case ")": found.append(.close)
            case "%": found.append(.percent)
            case "!" where isOperand(found.last): found.append(.factorial)
            case "²": found.append(.square)
            case "³": found.append(.cubed)
            case "√", "∛": found.append(.function(character == "√" ? .root : .cube)); if at < text.count, text[at] == "(" { at += 1 } else { closes = true }
            default: break
            }
        }
        return operands > 0 && !closes ? found : nil
    }
}

/// A long web address shown short: the site and its last few characters. The text itself keeps all of it.
public enum ShortLink {
    /// What to leave out (UTF-16): the first has a … in its place when `dots`.
    public struct Cut: Equatable, Sendable { public let range: NSRange, dots: Bool }
    static let long = 36, end = 10

    public static func cuts(in text: String) -> [(link: NSRange, url: URL, cuts: [Cut])] {
        guard text.contains("://"), let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return [] }
        let whole = text as NSString
        return detector.matches(in: text, range: NSRange(location: 0, length: whole.length)).compactMap { match in
            guard let url = match.url, ["http", "https"].contains(url.scheme?.lowercased() ?? ""), let host = url.host() else { return nil }
            let words = whole.substring(with: match.range) as NSString
            let site = words.range(of: host, options: .caseInsensitive)
            guard words.range(of: "://").location != NSNotFound, site.location != NSNotFound else { return nil }
            let lead = site.location + (host.lowercased().hasPrefix("www.") ? 4 : 0)
            var cuts = [Cut(range: NSRange(location: match.range.location, length: lead), dots: false)]
            let after = NSMaxRange(site) + 1, tail = words.length - end
            if words.length > long, tail - after > 3 {
                // Never through the middle of an emoji.
                let from = words.rangeOfComposedCharacterSequence(at: after).location, to = words.rangeOfComposedCharacterSequence(at: tail).location
                cuts.append(Cut(range: NSRange(location: match.range.location + from, length: to - from), dots: true))
            }
            return (match.range, url, cuts)
        }
    }
}
