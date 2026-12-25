import Foundation

/// Which country's public holidays a calendar on this Mac has (user's ask, 2026-12-25).
public enum HolidayCalendar {
    /// The country's code: from Apple's address (`…/holidays/sg_en.ics`), or from its name
    /// ("Holidays in Singapore"); "" for one that names no country known here.
    public static func country(title: String, address: String?, locale: Locale = .current) -> String {
        if let parts = address?.lowercased().split(separator: "/"), let file = parts.last, parts.contains("holidays"),
           let code = file.split(separator: "_").first, code.count == 2 { return code.uppercased() }
        // The longest name wins: "Guinea-Bissau" isn't "Guinea".
        let languages = [locale, Locale(identifier: "en")]
        let named = Locale.Region.isoRegions.map(\.identifier).filter { $0.count == 2 }.flatMap { code in
            languages.compactMap { $0.localizedString(forRegionCode: code) }.filter { title.localizedCaseInsensitiveContains($0) }.map { (code, $0.count) }
        }
        return named.max { $0.1 < $1.1 }?.0 ?? ""
    }

    /// The country a time zone is in, by the system's own list (`zone.tab`); nil for one like GMT.
    public static func country(of zone: String, table: String) -> String? {
        for line in table.split(separator: "\n") where !line.hasPrefix("#") {
            let parts = line.split(separator: "\t")
            if parts.count > 2, parts[2] == zone { return String(parts[0]) }
        }
        return oldNames[zone]
    }

    /// Names macOS still uses that the list has only under a newer one.
    private static let oldNames = [
        "Asia/Calcutta": "IN", "Asia/Katmandu": "NP", "Asia/Rangoon": "MM", "Asia/Choibalsan": "MN", "Asia/Chongqing": "CN", "Asia/Harbin": "CN", "Asia/Kashgar": "CN",
        "Europe/Kiev": "UA", "Europe/Uzhgorod": "UA", "Europe/Zaporozhye": "UA", "America/Godthab": "GL", "America/Shiprock": "US", "America/Santa_Isabel": "MX",
        "America/Montreal": "CA", "America/Nipigon": "CA", "America/Pangnirtung": "CA", "America/Rainy_River": "CA", "America/Thunder_Bay": "CA", "America/Yellowknife": "CA",
        "Australia/Currie": "AU", "Pacific/Enderbury": "KI", "Pacific/Johnston": "UM", "Pacific/Ponape": "FM", "Pacific/Truk": "FM",
    ]
}
