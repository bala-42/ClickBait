import CoreGraphics
import Foundation
import Testing
@testable import ClickBaitCore

struct UnitsTests {
    let us = Locale(identifier: "en_US"), uk = Locale(identifier: "en_GB"), german = Locale(identifier: "de_DE")
    let rates = ExchangeRates(answer: Data(#"[{"date":"2026-12-23","base":"EUR","quote":"GBP","rate":0.83718},{"date":"2026-12-24","base":"EUR","quote":"USD","rate":1.0695},{"date":"2026-12-24","base":"EUR","quote":"JPY","rate":173.21},{"date":"2026-12-24","base":"EUR","quote":"XXX","rate":9},{"date":"2026-12-24","base":"EUR","quote":"INR","rate":-1}]"#.utf8))

    private func said(_ text: String, _ locale: Locale? = nil) -> String? {
        guard let phrase = UnitPhrase(text, locale: locale ?? us) else { return nil }
        return [UnitMath.words(phrase.value, MeasureUnit.all(.length)[0], locale: us), phrase.from?.symbol ?? "-", phrase.to?.symbol ?? "-"].joined(separator: " ")
    }

    @Test(arguments: [
        ("5 ft to cm", "5 ft cm"), ("5ft in cm", "5 ft cm"), ("12*3 kg", "36 kg -"), ("12x3 kg", "36 kg -"), ("(2+3)*4", "20 - -"), ("1,000 m as km", "1,000 m km"),
        ("$20 in eur", "20 USD EUR"), ("20 pounds in euros", "20 GBP EUR"), ("20 pounds in kg", "20 lb kg"), ("£5", "5 GBP -"), ("S$ 10 to usd", "10 SGD USD"),
        ("5 in in cm", "5 in cm"), ("5 in", "5 in -"), ("12 to mi", "12 - mi"), ("-40 f to c", "-40 °F °C"), ("5 ft 6 in to cm", "5.5 ft cm"), ("5'6\" cm", "5.5 ft cm"),
        ("256 mb -> gib", "256 MB GiB"), ("60 miles per hour to km/h", "60 mph km/h"), ("3 fl oz to ml", "3 fl oz US ml"),
    ])
    func readsWhatsTyped(typed: String, meant: String) { #expect(said(typed) == meant) }

    @Test(arguments: ["", "cm", "5 ft to kg", "5 blorps", "12*", "(3", "1/0", "$5 to kg", "1,5", "1.2.3", "5 ft to", String(repeating: "(", count: 500)])
    func saysNothingWhenItCant(typed: String) { #expect(UnitPhrase(typed, locale: us) == nil) }

    @Test func followsTheRegion() {
        #expect(said("2 pints to l", uk) == "2 pt UK l" && said("2 pints to l") == "2 pt US l")
        #expect(UnitPhrase("1.000,5 m", locale: german)?.value == 1000.5 && UnitPhrase("1,5 m", locale: german)?.value == 1.5 && UnitPhrase("1.5 m", locale: german)?.value == 1.5)
        #expect(MeasureUnit.usual(.currency, locale: Locale(identifier: "en_SG")).to.symbol == "SGD")
        #expect(MeasureUnit.usual(.currency, locale: us).to.symbol == "EUR")
        #expect(MeasureUnit.usual(.currency, locale: Locale(identifier: "ar_AE")).to.symbol == "EUR")
    }

    @Test(arguments: [("5 km to ft", "16,404.2"), ("36 kg to lb", "79.3664"), ("37 c to f", "98.6"), ("0 k to c", "-273.15"), ("1 gal to l", "3.78541"), ("100 km/h to mph", "62.1371"),
                      ("256 mb to mib", "244.141"), ("1 wk to h", "168"), ("1 mm to mi", "6.21371E-7"), ("1234567 m to m", "1,234,567"), ("0 m to ft", "0")])
    func converts(typed: String, answer: String) throws {
        let phrase = try #require(UnitPhrase(typed, locale: us)), from = try #require(phrase.from), to = try #require(phrase.to)
        #expect(UnitMath.words(try #require(UnitMath.convert(phrase.value, from: from, to: to)), to, locale: us) == answer)
    }

    @Test func everyUnitGoesThereAndBack() throws {
        for kind in UnitKind.allCases where kind != .currency {
            let units = MeasureUnit.all(kind)
            #expect(Set(units.map(\.symbol)).count == units.count)
            for (from, to) in zip(units, units.dropFirst() + units.prefix(1)) {
                let there = try #require(UnitMath.convert(7, from: from, to: to)), back = try #require(UnitMath.convert(there, from: to, to: from))
                #expect(abs(back - 7) < 1e-9, "\(from.symbol) \(to.symbol)")
            }
        }
    }

    @Test func offersSixMore() {
        let length = MeasureUnit.all(.length), data = MeasureUnit.all(.data)
        #expect(UnitMath.also(5, from: length[3], to: length[5]).map(\.unit.symbol) == ["mm", "cm", "m", "in", "yd", "mi"])
        #expect(UnitMath.also(256, from: data[2], to: data[3]).map(\.unit.symbol) == ["KB", "TB", "KiB", "MiB", "GiB", "TiB"])
        #expect(UnitMath.also(0, from: length[0], to: length[1]).count == 6)
    }

    @Test func moneyGoesByTheSavedRates() throws {
        let rates = try #require(rates), usd = MeasureUnit.all(.currency)[0], eur = MeasureUnit.all(.currency)[1], inr = MeasureUnit.all(.currency)[4]
        #expect(UnitMath.words(try #require(UnitMath.convert(20, from: usd, to: eur, rates: rates)), eur, locale: us) == "18.70")
        #expect(UnitMath.convert(20, from: usd, to: eur) == nil)  // none saved yet
        #expect(UnitMath.convert(20, from: usd, to: inr, rates: rates) == nil && rates.rates["XXX"] == nil)  // a bad rate isn't kept
        #expect(try JSONDecoder().decode(ExchangeRates.self, from: JSONEncoder().encode(rates)) == rates)
        let day = try #require(rates.day)
        #expect(!rates.isOld(now: day + 7 * 86_400) && rates.isOld(now: day + 9 * 86_400))
        #expect(rates.isFresh() && !rates.isFresh(now: .now + 2 * 3600) && rates.date == "2026-12-24")
        #expect(ExchangeRates(answer: Data("<html>".utf8)) == nil && ExchangeRates(answer: Data(#"[{"date":"soon","base":"EUR","quote":"USD","rate":1}]"#.utf8)) == nil)
    }

    @Test func theMachineIsDrawnInsideItsBoxAndFoundUnderThePointer() {
        let size = CGSize(width: 240, height: 180)
        let view = Isometric(turn: 28, tilt: 0.5, x: 0...80, y: 0...40, z: 0...20, in: size)
        let spot = view.ground(view.point(33, 12, 7), z: 7)
        #expect(abs(spot.x - 33) < 1e-9 && abs(spot.y - 12) < 1e-9)
        let ring = Isometric.ring(x: 0...80, y: 0...40, corner: 4), box = CGRect(origin: .zero, size: size).insetBy(dx: -0.01, dy: -0.01)
        let outline = view.outline(foot: ring, lid: ring, bottom: 0, top: 20)
        #expect(outline.points.count > 6 && outline.points.allSatisfy(box.contains) && view.crease(ring, z: 20).points.count > 2)
    }
}
