import Foundation

/// A key on Toolbox's printing calculator (user's ask, 2026-12-30).
public enum CalcKey: String, CaseIterable, Sendable {
    case second = "2nd", sin, cos, tan, square = "x²", root = "√", ln, log, power = "xʸ", fraction = "x/y", open = "(", close = ")"
    case pi = "π", e, factorial = "x!", percent = "%", angle = "deg", memoryAdd = "M+", memory = "MR", answer = "ans"
    case seven = "7", eight = "8", nine = "9", four = "4", five = "5", six = "6", one = "1", two = "2", three = "3", zero = "0", point = ".", sign = "±"
    case divide = "÷", times = "×", minus = "−", plus = "+", clear = "C", delete = "⌫", equals = "="
    /// On the printer's own part: tears the paper off.
    case tear

    /// As they sit on the machine; = is two wide.
    public static let rows: [[CalcKey]] = [
        [.second, .sin, .cos, .tan, .seven, .eight, .nine, .divide],
        [.square, .root, .ln, .log, .four, .five, .six, .times],
        [.power, .fraction, .open, .close, .one, .two, .three, .minus],
        [.pi, .e, .factorial, .percent, .zero, .point, .sign, .plus],
        [.angle, .memoryAdd, .memory, .answer, .clear, .delete, .equals],
    ]

    /// What it does after 2nd, as written on it.
    public var second: String? {
        switch self {
        case .sin: "sin⁻¹"
        case .cos: "cos⁻¹"
        case .tan: "tan⁻¹"
        case .ln: "eˣ"
        case .log: "10ˣ"
        case .root: "³√"
        case .square: "x³"
        case .fraction: "1/x"
        default: nil
        }
    }

    /// The key for something typed: Return and delete are the notch's to tell.
    public init?(typed: Character) {
        switch typed {
        case "*", "x": self = .times
        case "/": self = .divide
        case "-": self = .minus
        case ",": self = .point
        case "^": self = .power
        case "!": self = .factorial
        case "\\": self = .fraction
        case "p": self = .pi
        case "s": self = .sin
        case "c": self = .cos
        case "t": self = .tan
        case "l": self = .ln
        case "r": self = .root
        default: self.init(rawValue: String(typed))
        }
    }
}

/// The printing calculator: a sum built up key by key, worked out on =, and its paper.
public struct Calculator: Sendable {
    /// A sum on the paper.
    public struct Line: Codable, Equatable, Sendable {
        public let sum: String
        public var answer: String
        public let value: Double
    }

    enum Function: String { case sin, cos, tan, asin = "sin⁻¹", acos = "cos⁻¹", atan = "tan⁻¹", ln, log, root = "√", cube = "³√", log2 = "log₂", ceil, floor }

    enum Token: Equatable {
        case digit(Character), number(Double), plus, minus, times, divide, power, fraction, negative
        case open, close, pi, e, answer, function(Function), square, cubed, inverse, factorial, percent
    }

    enum Wrong: Error { case sum, zero, size }

    /// The most the paper keeps, and a sum's longest.
    public static let most = 50, longest = 60

    var tokens: [Token] = []
    /// = was pressed and nothing since.
    public private(set) var done = false
    public private(set) var result = ""
    public private(set) var value = 0.0
    public private(set) var memory = 0.0
    public private(set) var degrees = true
    public private(set) var second = false
    /// Why the last sum didn't work out.
    public private(set) var trouble: String?
    public private(set) var paper: [Line]

    public init(paper: [Line] = []) {
        self.paper = Array(paper.suffix(Self.most))
        value = self.paper.last?.value ?? 0
    }

    /// Large on the screen: the answer, or the sum so far. Small: the sum it's the answer of, or what went wrong.
    public var screen: String { done ? result : tokens.isEmpty ? "0" : words }
    public var note: String { trouble ?? (done ? words + " =" : "") }

    /// True when it printed a line.
    @discardableResult public mutating func press(_ key: CalcKey) -> Bool {
        if key != .equals { trouble = nil }
        let second = second
        if key != .second, key.second != nil { self.second = false }
        switch key {
        case .second: self.second.toggle()
        case .angle: degrees.toggle()
        case .clear: (tokens, done, result) = ([], false, "")
        case .delete: if done { (done, result) = (false, "") } else { _ = tokens.popLast() }
        case .tear: paper = []
        case .equals: return work()
        case .memoryAdd: do { memory += done || tokens.isEmpty ? value : try answered() } catch { say(error) }
        case .memory: add(.number(memory))
        case .sign: flip()
        case .fraction where second: add(.inverse)
        case .fraction: if done { swap() } else { add(.fraction) }
        case .sin: add(.function(second ? .asin : .sin))
        case .cos: add(.function(second ? .acos : .cos))
        case .tan: add(.function(second ? .atan : .tan))
        case .root: add(.function(second ? .cube : .root))
        case .ln: if second { add(.e); add(.power) } else { add(.function(.ln)) }
        case .log: if second { add(.number(10)); add(.power) } else { add(.function(.log)) }
        case .square: add(second ? .cubed : .square)
        case .power: add(.power)
        case .open: add(.open)
        case .close: add(.close)
        case .pi: add(.pi)
        case .e: add(.e)
        case .factorial: add(.factorial)
        case .percent: add(.percent)
        case .answer: add(.answer)
        case .plus: add(.plus)
        case .minus: add(.minus)
        case .times: add(.times)
        case .divide: add(.divide)
        case .point: if !number.contains(".") { add(.digit(".")) }
        case .zero, .one, .two, .three, .four, .five, .six, .seven, .eight, .nine: add(.digit(Character(key.rawValue)))
        }
        return false
    }

    /// An answer off the paper, into the sum.
    public mutating func reuse(_ line: Line) {
        trouble = nil
        add(.number(line.value))
    }

    private func answered() throws -> Double { try Self.value(of: tokens, degrees: degrees, answer: value) }

    static func value(of tokens: [Token], degrees: Bool = true, answer: Double) throws -> Double {
        var sum = try Sum(tokens, degrees: degrees, answer: answer)
        return try sum.answer()
    }

    /// The digits being typed.
    private var number: String {
        guard !done else { return "" }
        return String(tokens.reversed().prefix { if case .digit = $0 { true } else { false } }.compactMap { if case .digit(let digit) = $0 { digit } else { nil } }.reversed())
    }

    private static func carriesOn(_ token: Token) -> Bool { [.plus, .minus, .times, .divide, .power, .fraction, .square, .cubed, .inverse, .factorial, .percent].contains(token) }

    private mutating func add(_ token: Token) {
        if done { (tokens, done, result) = (Self.carriesOn(token) ? [.answer] : [], false, "") }
        // A second sign takes the first one's place; a minus after × or ÷ is a negative.
        let signs: [Token] = [.plus, .minus, .times, .divide]
        if signs.contains(token), let last = tokens.last, signs.contains(last), !(token == .minus && [.times, .divide].contains(last)) { tokens.removeLast() }
        guard tokens.count < Self.longest else { return }
        if tokens.isEmpty, Self.carriesOn(token), token != .minus { tokens = [.answer] }
        tokens.append(token)
    }

    /// ± turns the number being typed, or the answer.
    private mutating func flip() {
        if done { (tokens, done, result) = ([.negative, .answer], false, ""); return }
        var index = tokens.count
        while index > 0 {
            switch tokens[index - 1] {
            case .digit, .number, .pi, .e, .answer: index -= 1; continue
            default: break
            }
            break
        }
        if index > 0, tokens[index - 1] == .negative { tokens.remove(at: index - 1) } else { tokens.insert(.negative, at: index) }
    }

    private mutating func work() -> Bool {
        guard !done, !tokens.isEmpty else { return false }
        do {
            let answer = try answered()
            result = tokens.contains(.fraction) ? Self.fraction(answer) ?? Self.words(answer) : Self.words(answer)
            (trouble, done) = (nil, true)
            paper = Array((paper + [Line(sum: words, answer: result, value: answer)]).suffix(Self.most))
            value = answer
            return true
        } catch {
            say(error)
            return false
        }
    }

    private mutating func say(_ error: Error) {
        trouble = switch error as? Wrong {
        case .zero: "can't divide by 0"
        case .size: "too big"
        default: "check the sum"
        }
    }

    /// The answer as a fraction, or back; its line on the paper too.
    private mutating func swap() {
        guard let fraction = Self.fraction(value) else { return }
        result = result == fraction ? Self.words(value) : fraction
        if !paper.isEmpty { paper[paper.count - 1].answer = result }
    }

    /// The sum as it's written.
    public var words: String {
        var text = ""
        for (index, token) in tokens.enumerated() {
            let before = index > 0 ? tokens[index - 1] : nil
            // "5·36", not "536".
            switch (before, token) {
            case (.digit, .number), (.number, .number), (.number, .digit): text += "·"
            default: break
            }
            let written = switch token {
            case .digit(let digit): String(digit)
            case .number(let value): Self.words(value)
            case .plus: " + "
            case .minus: index == 0 || before.map { [.times, .divide].contains($0) } == true ? "−" : " − "
            case .times: " × "
            case .divide: " ÷ "
            case .power: "^"
            case .fraction: "/"
            case .negative: "−"
            case .open: "("
            case .close: ")"
            case .pi: "π"
            case .e: "e"
            case .answer: "ans"
            case .function(let function): function.rawValue + "("
            case .square: "²"
            case .cubed: "³"
            case .inverse: "⁻¹"
            case .factorial: "!"
            case .percent: "%"
            }
            text += written
        }
        return text.trimmingCharacters(in: .whitespaces)
    }

    /// Twelve figures: what a Double can't hold exactly never shows (0.1 + 0.2 is 0.3).
    public static func words(_ value: Double) -> String {
        let size = abs(value)
        guard size >= 1e-14 else { return "0" }
        let small = size >= 1e12 || size < 1e-6
        var text = String(format: small ? "%.8e" : "%.12g", value)
        if small {
            let parts = text.components(separatedBy: "e")
            var head = parts[0]
            while head.contains("."), head.hasSuffix("0") || head.hasSuffix(".") { head.removeLast() }
            text = head + "e" + String(Int(parts.last ?? "") ?? 0)
        }
        return text.replacingOccurrences(of: "-", with: "−")
    }

    /// Nil when it's whole, or no fraction with a bottom under 10,000 is it.
    static func fraction(_ value: Double) -> String? {
        var rest = abs(value), top = (1.0, 0.0), bottom = (0.0, 1.0)
        guard rest < 1e9 else { return nil }
        for _ in 0..<20 {
            let whole = rest.rounded(.down)
            (top, bottom) = ((whole * top.0 + top.1, top.0), (whole * bottom.0 + bottom.1, bottom.0))
            guard bottom.0 < 10_000 else { return nil }
            if abs(abs(value) - top.0 / bottom.0) < 1e-11 { return bottom.0 == 1 ? nil : "\(value < 0 ? "−" : "")\(Int(top.0))/\(Int(bottom.0))" }
            rest = 1 / (rest - whole)
        }
        return nil
    }

    /// Works a sum out: × and ÷ before + and −, powers before those, brackets left open closed at the end.
    private struct Sum {
        private enum Part: Equatable { case number(Double), sign(Token) }
        private var parts: [Part] = []
        private var at = 0
        private let degrees: Bool, last: Double

        init(_ tokens: [Token], degrees: Bool, answer: Double) throws {
            (self.degrees, last) = (degrees, answer)
            var digits = ""
            for token in tokens + [.close] {
                if case .digit(let digit) = token { digits.append(digit); continue }
                if !digits.isEmpty {
                    guard let number = Double(digits) ?? Double(digits + "0") else { throw Wrong.sum }
                    parts.append(.number(number))
                    digits = ""
                }
                if case .number(let number) = token { parts.append(.number(number)) } else { parts.append(.sign(token)) }
            }
            parts.removeLast()
        }

        mutating func answer() throws -> Double {
            let value = try sum()
            guard at == parts.count, !value.isNaN else { throw Wrong.sum }
            guard value.isFinite else { throw Wrong.size }
            return value
        }

        private var next: Token? { if at < parts.count, case .sign(let token) = parts[at] { token } else { nil } }
        private mutating func take(_ token: Token) -> Bool {
            guard next == token else { return false }
            at += 1
            return true
        }

        /// 200 + 10% is 220, as on a desk calculator.
        private mutating func sum() throws -> Double {
            var total = try product().value
            while let sign = next, sign == .plus || sign == .minus {
                at += 1
                let (value, percent) = try product()
                total += (sign == .plus ? 1 : -1) * (percent ? total * value : value)
            }
            return total
        }

        private mutating func product() throws -> (value: Double, percent: Bool) {
            var (value, percent) = try signed()
            while at < parts.count {
                if take(.times) {
                    value *= try signed().value
                } else if take(.divide) {
                    let by = try signed().value
                    guard by != 0 else { throw Wrong.zero }
                    value /= by
                } else if startsOne {
                    value *= try signed().value  // 2π, 3(4 + 5)
                } else { break }
                percent = false
            }
            return (value, percent)
        }

        private var startsOne: Bool {
            guard at < parts.count else { return false }
            switch parts[at] {
            case .number, .sign(.open), .sign(.pi), .sign(.e), .sign(.answer), .sign(.function): return true
            default: return false
            }
        }

        private mutating func signed() throws -> (value: Double, percent: Bool) {
            if take(.minus) || take(.negative) {
                let (value, percent) = try signed()
                return (-value, percent)
            }
            let (value, percent) = try ended()
            guard take(.power) else { return (value, percent) }
            return (pow(value, try signed().value), false)
        }

        /// With what's written after it: ², ³, ⁻¹, !, %, and a fraction's bottom.
        private mutating func ended() throws -> (value: Double, percent: Bool) {
            var value = try one(), percent = false
            while let token = next {
                switch token {
                case .square: value *= value
                case .cubed: value *= value * value
                case .inverse:
                    guard value != 0 else { throw Wrong.zero }
                    value = 1 / value
                case .factorial:
                    guard value >= 0, value.rounded() == value else { throw Wrong.sum }
                    guard value <= 170 else { throw Wrong.size }
                    value = stride(from: 2, through: value, by: 1).reduce(1, *)
                case .percent: value /= 100
                case .fraction:
                    at += 1
                    let bottom = try one()
                    guard bottom != 0 else { throw Wrong.zero }
                    value /= bottom
                    percent = false
                    continue
                default: return (value, percent)
                }
                percent = token == .percent
                at += 1
            }
            return (value, percent)
        }

        private mutating func one() throws -> Double {
            guard at < parts.count else { throw Wrong.sum }
            let part = parts[at]
            at += 1
            switch part {
            case .number(let value): return value
            case .sign(.pi): return .pi
            case .sign(.e): return M_E
            case .sign(.answer): return last
            case .sign(.open), .sign(.function):
                let value = try sum()
                if at < parts.count, !take(.close) { throw Wrong.sum }
                if case .sign(.function(let function)) = part { return try work(function, value) }
                return value
            default: throw Wrong.sum
            }
        }

        private func work(_ function: Function, _ x: Double) throws -> Double {
            let turned = degrees ? x * .pi / 180 : x, back = degrees ? 180 / Double.pi : 1
            // Whole quarter turns are exact: sin 180° is 0, tan 90° isn't anything.
            let quarter = degrees && x.truncatingRemainder(dividingBy: 90) == 0 ? Int(abs(x / 90).truncatingRemainder(dividingBy: 2)) : nil
            switch function {
            case .sin: return quarter == 0 ? 0 : Darwin.sin(turned)
            case .cos: return quarter == 1 ? 0 : Darwin.cos(turned)
            case .tan:
                guard quarter != 1 else { throw Wrong.sum }
                return quarter == 0 ? 0 : Darwin.tan(turned)
            case .asin: return Darwin.asin(x) * back
            case .acos: return Darwin.acos(x) * back
            case .atan: return Darwin.atan(x) * back
            case .ln, .log, .log2:
                guard x > 0 else { throw Wrong.sum }
                return function == .ln ? Darwin.log(x) : function == .log ? log10(x) : Darwin.log2(x)
            case .ceil: return x.rounded(.up)
            case .floor: return x.rounded(.down)
            case .root: return x.squareRoot()
            case .cube: return cbrt(x)
            }
        }
    }
}
