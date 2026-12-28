import ClickBaitCore
import Foundation
import Observation

/// Toolbox's Units (user's ask, 2026-12-28): what's typed, the two units, and the day's rates.
@MainActor @Observable
final class UnitsModel {
    static let shared = UnitsModel(file: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appending(path: "ClickBait/Units/rates.json"))

    /// "5 ft to cm", a sum, or a number: the units it names are chosen.
    var text = "1" { didSet { if text != oldValue { read() } } }
    private(set) var value: Double? = 1
    private(set) var kind = UnitKind.length
    private(set) var from: MeasureUnit
    private(set) var to: MeasureUnit
    private(set) var rates: ExchangeRates?
    private(set) var fetching = false
    private(set) var failed = false
    /// Set by the app delegate.
    @ObservationIgnored var internet: InternetMode?
    @ObservationIgnored private let file: URL

    init(file: URL) {
        self.file = file
        (from, to) = MeasureUnit.usual(.length)
        rates = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(ExchangeRates.self, from: $0) }
    }

    var answer: Double? { value.flatMap { UnitMath.convert($0, from: from, to: to, rates: rates) } }
    var also: [(unit: MeasureUnit, value: Double)] { value.map { UnitMath.also($0, from: from, to: to, rates: rates) } ?? [] }

    private func read() {
        let phrase = UnitPhrase(text)
        value = phrase?.value
        guard let phrase else { return }
        if let kind = (phrase.from ?? phrase.to)?.kind, kind != self.kind { turn(to: kind) }
        if let from = phrase.from { setFrom(from) }
        if let to = phrase.to { setTo(to) }
    }

    /// A key on the machine: its usual two units, with the number kept.
    func choose(_ kind: UnitKind) {
        SoundCues.play(.key)
        guard kind != self.kind else { return }
        turn(to: kind)
        plain()
    }

    func chooseFrom(_ unit: MeasureUnit) { setFrom(unit); plain() }
    func chooseTo(_ unit: MeasureUnit) { setTo(unit); plain() }
    func swap() { (from, to) = (to, from); plain() }

    private func turn(to kind: UnitKind) {
        self.kind = kind
        (from, to) = MeasureUnit.usual(kind)
        if kind == .currency { refresh() }
    }

    /// Never the same unit on both sides: the other takes its place.
    private func setFrom(_ unit: MeasureUnit) {
        if unit == to { to = from }
        from = unit
    }

    private func setTo(_ unit: MeasureUnit) {
        if unit == from { from = to }
        to = unit
    }

    /// The typed units no longer hold: only the number stays.
    private func plain() { text = UnitMath.words(value ?? 1, MeasureUnit.all(.length)[0], grouped: false) }

    func copy(_ value: Double, _ unit: MeasureUnit) {
        Clipboard.copy(UnitMath.words(value, unit, grouped: false))
        ToolHooks.say("copied to Clipboard")
    }

    /// The whole table, only with Internet Mode on: nothing about the amount or the currencies goes out.
    /// `always`: Internet Mode was just switched on (user's ask, 2026-12-28); else for money, and not twice in an hour.
    func refresh(always: Bool = false) {
        guard always || (kind == .currency && rates?.isFresh() != true), let internet, internet.isOn, !fetching, let address = ExchangeRates.address else { return }
        (fetching, failed) = (true, false)
        internet.record("exchange rates (frankfurter.dev)")
        Task {
            var request = URLRequest(url: address, timeoutInterval: 12)
            request.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
            let answer = try? await URLSession(configuration: .ephemeral).data(for: request)
            fetching = false
            guard let answer, (answer.1 as? HTTPURLResponse)?.statusCode == 200, let new = ExchangeRates(answer: answer.0) else {
                failed = true
                Log.app.error("Units: no new rates")
                return
            }
            keep(new)
        }
    }

    func keep(_ new: ExchangeRates) {
        rates = new
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(new).write(to: file, options: .atomic)
        } catch { Log.app.error("Units: couldn't save the rates: \(error.localizedDescription, privacy: .public)") }
    }
}
