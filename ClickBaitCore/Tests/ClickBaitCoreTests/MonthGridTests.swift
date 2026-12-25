import ClickBaitCore
import Foundation
import Testing

struct MonthGridTests {
    private func calendar(firstWeekday: Int) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.locale = Locale(identifier: "en_US")
        calendar.firstWeekday = firstWeekday
        return calendar
    }

    @Test(arguments: [(1, 2), (2, 1)])  // 1 December 2026 is a Tuesday
    func decemberStartsOnItsWeekday(firstWeekday: Int, blanks: Int) throws {
        let calendar = calendar(firstWeekday: firstWeekday)
        let date = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 24)))
        let weeks = MonthGrid.weeks(of: date, calendar: calendar)
        #expect(weeks.allSatisfy { $0.count == 7 })
        #expect(weeks[0].prefix { $0 == nil }.count == blanks)
        #expect(weeks.joined().compactMap { $0 } == Array(1...31))
    }

    @Test func aMonthThatFillsItsWeeksHasNoBlanks() throws {
        let calendar = calendar(firstWeekday: 2)  // February 2027: Monday the 1st to Sunday the 28th
        let date = try #require(calendar.date(from: DateComponents(year: 2027, month: 2, day: 10)))
        #expect(MonthGrid.weeks(of: date, calendar: calendar).count == 4)
    }

    @Test(arguments: [
        ("2026-12-25T09:00:00Z", "2026-12-25T10:00:00Z", [25]),
        ("2026-12-25T00:00:00Z", "2026-12-26T00:00:00Z", [25]),  // ends at midnight
        ("2026-12-25T09:00:00Z", "2026-12-25T09:00:00Z", [25]),  // no length
        ("2026-12-30T00:00:00Z", "2027-01-03T00:00:00Z", [30, 31]),
        ("2026-11-28T00:00:00Z", "2026-12-03T00:00:00Z", [1, 2]),
        ("2027-01-01T00:00:00Z", "2027-01-02T00:00:00Z", []),
        ("2026-11-30T00:00:00Z", "2026-12-01T00:00:00Z", []),
    ])
    func anEventIsOnItsDaysOfTheMonth(start: String, end: String, days: [Int]) throws {
        let read = ISO8601DateFormatter()
        let from = try #require(read.date(from: start)), to = try #require(read.date(from: end)), month = try #require(read.date(from: "2026-12-10T00:00:00Z"))
        #expect(MonthGrid.days(from: from, to: to, in: month, calendar: calendar(firstWeekday: 1)) == Set(days))
    }

    @Test func lettersStartOnTheFirstWeekday() {
        #expect(MonthGrid.letters(calendar: calendar(firstWeekday: 2)) == ["M", "T", "W", "T", "F", "S", "S"])
    }
}
