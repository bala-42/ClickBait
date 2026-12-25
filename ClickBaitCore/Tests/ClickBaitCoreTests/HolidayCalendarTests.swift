import Foundation
import Testing
@testable import ClickBaitCore

struct HolidayCalendarTests {
    private func country(_ title: String, _ address: String? = nil, _ locale: String = "en_SG") -> String {
        HolidayCalendar.country(title: title, address: address, locale: Locale(identifier: locale))
    }

    @Test func aHolidayCalendarSaysItsCountry() {
        #expect(country("Holidays in Singapore", "https://calendars.icloud.com/holidays/sg_en.ics") == "SG")
        #expect(country("My days off", "webcal://calendars.icloud.com/holidays/jp_ja.ics/") == "JP")
        #expect(country("Holidays in Singapore") == "SG")  // Google's, by name
        #expect(country("US Holidays", "https://calendars.icloud.com/holidays/us_en.ics") == "US")
        #expect(country("Feiertage in Deutschland", nil, "de_DE") == "DE")
        #expect(country("Holidays in Guinea-Bissau") == "GW")
        #expect(country("Holidays") == "")
    }

    @Test func theTimeZoneSaysTheCountry() throws {
        let table = try String(contentsOfFile: "/usr/share/zoneinfo/zone.tab", encoding: .utf8)
        for (zone, country) in ["Asia/Singapore": "SG", "Asia/Tokyo": "JP", "America/New_York": "US", "Asia/Calcutta": "IN"] {
            #expect(HolidayCalendar.country(of: zone, table: table) == country)
        }
        #expect(TimeZone.knownTimeZoneIdentifiers.filter { HolidayCalendar.country(of: $0, table: table) == nil && !$0.hasPrefix("Antarctica/") } == ["GMT"])
    }
}
