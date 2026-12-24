import Foundation

/// A month as a calendar page shows it: weeks of seven days, nil where the month isn't. Pure.
public enum MonthGrid {
    public static func weeks(of date: Date, calendar: Calendar) -> [[Int?]] {
        guard let days = calendar.range(of: .day, in: .month, for: date),
              let first = calendar.dateInterval(of: .month, for: date)?.start else { return [] }
        let blanks = (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
        var cells: [Int?] = Array(repeating: nil, count: blanks) + days.map { $0 }
        cells += Array(repeating: nil, count: (7 - cells.count % 7) % 7)
        return stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<$0 + 7]) }
    }

    /// The weekdays' letters, from the calendar's first day of the week.
    public static func letters(calendar: Calendar) -> [String] {
        let all = calendar.veryShortStandaloneWeekdaySymbols, first = calendar.firstWeekday - 1
        return Array(all[first...] + all[..<first])
    }
}
