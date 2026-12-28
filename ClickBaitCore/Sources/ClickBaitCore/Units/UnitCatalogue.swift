import Foundation

/// What Toolbox's Units converts (user's ask, 2026-12-28), in the order of its machine's keys.
public enum UnitKind: String, CaseIterable, Sendable {
    case length, weight, temperature, volume, speed, data, time, currency
}

/// One unit. `factor` and `offset` take it to its kind's base (metre, kilogram, kelvin, litre, metre a second,
/// byte, second); a currency goes by the rates instead.
public struct MeasureUnit: Hashable, Sendable {
    public let kind: UnitKind
    public let symbol: String
    public let name: String
    /// What it's called when typed, lowercased, its symbol aside.
    let words: [String]
    let factor: Double
    let offset: Double

    init(_ kind: UnitKind, _ symbol: String, _ name: String, _ words: String = "", _ factor: Double = 1, offset: Double = 0) {
        (self.kind, self.symbol, self.name, self.factor, self.offset) = (kind, symbol, name, factor, offset)
        self.words = words.split(separator: "|").map(String.init)
    }

    public static func all(_ kind: UnitKind) -> [MeasureUnit] { byKind[kind] ?? [] }

    /// What a kind opens on. Money: dollars into the Mac's own currency, else euros.
    public static func usual(_ kind: UnitKind, locale: Locale = .current) -> (from: MeasureUnit, to: MeasureUnit) {
        let mine = locale.currency?.identifier ?? "EUR"
        let pair: (String, String) = switch kind {
        case .length: ("cm", "in")
        case .weight: ("kg", "lb")
        case .temperature: ("°C", "°F")
        case .volume: ("l", locale.region == .unitedKingdom ? "gal UK" : "gal US")
        case .speed: ("km/h", "mph")
        case .data: ("MB", "MiB")
        case .time: ("h", "min")
        case .currency: ("USD", mine == "USD" || !currencies.contains(mine) ? "EUR" : mine)
        }
        let units = all(kind)
        return (units.first { $0.symbol == pair.0 } ?? units[0], units.first { $0.symbol == pair.1 } ?? units[1])
    }

    /// The ones a typed word can mean: "pounds" is a weight and money. Gallons, pints and fluid
    /// ounces are the region's own first.
    static func meant(by typed: String, locale: Locale) -> [MeasureUnit] {
        let word = typed.trimmingCharacters(in: .whitespaces)
        guard !word.isEmpty else { return [] }
        let small = word.lowercased(), british = locale.region == .unitedKingdom
        let exact = everyone.filter { $0.symbol == word }
        if !exact.isEmpty { return exact }
        return everyone.filter { $0.symbol.lowercased() == small || $0.words.contains(small) }
            .sorted { british && $0.symbol.hasSuffix("UK") && !$1.symbol.hasSuffix("UK") }
    }

    private static let everyone = UnitKind.allCases.flatMap(all)

    /// The European Central Bank's, as Frankfurter gives them.
    static let currencies = ["USD", "EUR", "GBP", "JPY", "INR", "SGD", "AUD", "CAD", "CHF", "CNY", "HKD", "NZD", "MYR", "THB", "IDR", "PHP", "KRW", "SEK",
                             "NOK", "DKK", "PLN", "CZK", "HUF", "RON", "ISK", "TRY", "ILS", "ZAR", "BRL", "MXN"]
    private static let money = [
        "USD": "$|us$|dollar|dollars|us dollar|us dollars|usd", "EUR": "€|euro|euros", "GBP": "£|pound|pounds|quid|british pounds|pounds sterling",
        "JPY": "¥|yen|japanese yen", "INR": "₹|rs|rupee|rupees|indian rupees", "SGD": "s$|singapore dollar|singapore dollars", "AUD": "a$|australian dollars",
        "CAD": "c$|canadian dollars", "CHF": "franc|francs|swiss francs", "CNY": "yuan|rmb|renminbi", "HKD": "hk$|hong kong dollars", "NZD": "nz$|new zealand dollars",
        "MYR": "rm|ringgit", "THB": "฿|baht", "IDR": "rp|rupiah", "PHP": "₱|philippine pesos", "KRW": "₩|won|korean won", "SEK": "swedish krona", "NOK": "norwegian krone",
        "DKK": "danish krone", "PLN": "zł|zloty|złoty", "TRY": "₺|lira|turkish lira", "ILS": "₪|shekel|shekels", "ZAR": "rand", "BRL": "r$|real|reais", "MXN": "mexican pesos",
    ]

    private static let byKind: [UnitKind: [MeasureUnit]] = [
        .length: [
            .init(.length, "mm", "Millimetres", "millimetre|millimetres|millimeter|millimeters", 0.001),
            .init(.length, "cm", "Centimetres", "centimetre|centimetres|centimeter|centimeters", 0.01),
            .init(.length, "m", "Metres", "metre|metres|meter|meters"),
            .init(.length, "km", "Kilometres", "kilometre|kilometres|kilometer|kilometers|kms", 1000),
            .init(.length, "in", "Inches", "inch|inches|\"|″", 0.0254),
            .init(.length, "ft", "Feet", "foot|feet|'|′", 0.3048),
            .init(.length, "yd", "Yards", "yard|yards|yds", 0.9144),
            .init(.length, "mi", "Miles", "mile|miles", 1609.344),
        ],
        .weight: [
            .init(.weight, "mg", "Milligrams", "milligram|milligrams", 0.000_001),
            .init(.weight, "g", "Grams", "gram|grams", 0.001),
            .init(.weight, "kg", "Kilograms", "kilogram|kilograms|kilo|kilos|kgs"),
            .init(.weight, "t", "Tonnes", "tonne|tonnes", 1000),
            .init(.weight, "oz", "Ounces", "ounce|ounces", 0.028_349_523_125),
            .init(.weight, "lb", "Pounds", "lbs|pound|pounds", 0.453_592_37),
            .init(.weight, "st", "Stone", "stone|stones", 6.350_293_18),
        ],
        .temperature: [
            .init(.temperature, "°C", "Celsius", "c|celsius|degrees celsius", offset: 273.15),
            .init(.temperature, "°F", "Fahrenheit", "f|fahrenheit|degrees fahrenheit", 5.0 / 9, offset: 459.67 * 5 / 9),
            .init(.temperature, "K", "Kelvin", "kelvin|kelvins"),
        ],
        .volume: [
            .init(.volume, "ml", "Millilitres", "millilitre|millilitres|milliliter|milliliters", 0.001),
            .init(.volume, "l", "Litres", "litre|litres|liter|liters"),
            .init(.volume, "m³", "Cubic metres", "m3|cubic metre|cubic metres|cubic meters", 1000),
            .init(.volume, "cup US", "US cups", "cup|cups|us cups", 0.236_588_236_5),
            .init(.volume, "fl oz US", "US fluid ounces", "fl oz|floz|fluid ounce|fluid ounces", 0.029_573_529_562_5),
            .init(.volume, "pt US", "US pints", "pt|pint|pints|us pints", 0.473_176_473),
            .init(.volume, "gal US", "US gallons", "gal|gallon|gallons|us gallons", 3.785_411_784),
            .init(.volume, "fl oz UK", "UK fluid ounces", "fl oz|floz|fluid ounce|fluid ounces", 0.028_413_062_5),
            .init(.volume, "pt UK", "UK pints", "pt|pint|pints|uk pints", 0.568_261_25),
            .init(.volume, "gal UK", "UK gallons", "gal|gallon|gallons|uk gallons", 4.546_09),
        ],
        .speed: [
            .init(.speed, "m/s", "Metres a second", "metres per second|meters per second|mps"),
            .init(.speed, "km/h", "Kilometres an hour", "kmh|kph|kmph|kilometres per hour|kilometers per hour", 1 / 3.6),
            .init(.speed, "mph", "Miles an hour", "mi/h|miles per hour", 0.447_04),
            .init(.speed, "kn", "Knots", "knot|knots|kt|kts", 1852.0 / 3600),
            .init(.speed, "ft/s", "Feet a second", "fps|feet per second", 0.3048),
        ],
        .data: [
            .init(.data, "B", "Bytes", "byte|bytes"),
            .init(.data, "KB", "Kilobytes", "kilobyte|kilobytes", 1e3),
            .init(.data, "MB", "Megabytes", "megabyte|megabytes", 1e6),
            .init(.data, "GB", "Gigabytes", "gigabyte|gigabytes|gigs", 1e9),
            .init(.data, "TB", "Terabytes", "terabyte|terabytes", 1e12),
            .init(.data, "KiB", "Kibibytes", "kibibytes", 1024),
            .init(.data, "MiB", "Mebibytes", "mebibytes", 1_048_576),
            .init(.data, "GiB", "Gibibytes", "gibibytes", 1_073_741_824),
            .init(.data, "TiB", "Tebibytes", "tebibytes", 1_099_511_627_776),
        ],
        .time: [
            .init(.time, "ms", "Milliseconds", "millisecond|milliseconds", 0.001),
            .init(.time, "s", "Seconds", "sec|secs|second|seconds"),
            .init(.time, "min", "Minutes", "mins|minute|minutes", 60),
            .init(.time, "h", "Hours", "hr|hrs|hour|hours", 3600),
            .init(.time, "d", "Days", "day|days", 86_400),
            .init(.time, "wk", "Weeks", "week|weeks|wks", 604_800),
            .init(.time, "yr", "Years of 365 days", "year|years|yrs", 31_536_000),
        ],
        .currency: currencies.map { .init(.currency, $0, Locale(identifier: "en_GB").localizedString(forCurrencyCode: $0) ?? $0, money[$0] ?? "") },
    ]
}

/// The day's central bank rates, one table for every currency, so asking for it says nothing about what's looked at.
public struct ExchangeRates: Codable, Equatable, Sendable {
    /// The dollar's, "2026-12-28".
    public let date: String
    /// Of each for one euro.
    public let rates: [String: Double]
    public let fetched: Date

    /// Many central banks' together: v1 is the European one's alone, which stood still from 24 to 28 December 2026.
    public static let address = URL(string: "https://api.frankfurter.dev/v2/rates?base=EUR")

    /// Frankfurter's answer; nil if it isn't one.
    public init?(answer: Data, fetched: Date = .now) {
        struct Row: Decodable { let base: String, quote: String, date: String, rate: Double }
        guard let rows = try? JSONDecoder().decode([Row].self, from: answer) else { return nil }
        let good = rows.filter { $0.base == "EUR" && MeasureUnit.currencies.contains($0.quote) && $0.rate.isFinite && $0.rate > 0 }
        guard let dollar = good.first(where: { $0.quote == "USD" }), Self.day(dollar.date) != nil else { return nil }
        (date, rates, self.fetched) = (dollar.date, Dictionary(good.map { ($0.quote, $0.rate) }) { $1 }.merging(["EUR": 1]) { $1 }, fetched)
    }

    public var day: Date? { Self.day(date) }
    /// More than a week old: said out loud.
    public func isOld(now: Date = .now) -> Bool { day.map { now.timeIntervalSince($0) > 8 * 86_400 } ?? true }
    /// Asked for in the last hour.
    public func isFresh(now: Date = .now) -> Bool { abs(now.timeIntervalSince(fetched)) < 3600 }

    private static func day(_ text: String) -> Date? { try? Date(text, strategy: .iso8601.year().month().day()) }
}

public enum UnitMath {
    /// Nil for two kinds, or money without its rate.
    public static func convert(_ value: Double, from: MeasureUnit, to: MeasureUnit, rates: ExchangeRates? = nil) -> Double? {
        guard from.kind == to.kind else { return nil }
        let result: Double
        if from.kind == .currency {
            guard let one = rates?.rates[from.symbol], let other = rates?.rates[to.symbol] else { return nil }
            result = value / one * other
        } else {
            result = (value * from.factor + from.offset - to.offset) / to.factor
        }
        return result.isFinite ? result : nil
    }

    /// Up to six more of the same kind, the handiest sizes, in their usual order.
    public static func also(_ value: Double, from: MeasureUnit, to: MeasureUnit, rates: ExchangeRates? = nil) -> [(unit: MeasureUnit, value: Double)] {
        let others = MeasureUnit.all(from.kind).filter { $0 != from && $0 != to }
            .compactMap { unit in convert(value, from: from, to: unit, rates: rates).map { (unit: unit, value: $0) } }
        guard from.kind != .currency, value != 0 else { return Array(others.prefix(6)) }
        func far(_ value: Double) -> Double { value == 0 ? 0 : abs(log10(abs(value))) }
        let cut = others.map { far($0.value) }.sorted().prefix(6).last ?? 0
        return Array(others.filter { far($0.value) <= cut }.prefix(6))
    }

    /// Six figures or every whole one, as the Mac's region writes them; money to the cent.
    public static func words(_ value: Double, _ unit: MeasureUnit, locale: Locale = .current, grouped: Bool = true) -> String {
        let size = abs(value)
        let style = FloatingPointFormatStyle<Double>.number.locale(locale).grouping(grouped ? .automatic : .never)
        if size != 0, size >= 1e15 || size < 1e-6 { return value.formatted(style.notation(.scientific).precision(.significantDigits(1...6))) }
        if unit.kind == .currency, size >= 0.01 || size == 0 { return value.formatted(style.precision(.fractionLength(2))) }
        let places = size == 0 ? 0 : min(max(5 - Int(log10(size).rounded(.down)), 0), 12)
        return value.formatted(style.precision(.fractionLength(0...places)))
    }
}
