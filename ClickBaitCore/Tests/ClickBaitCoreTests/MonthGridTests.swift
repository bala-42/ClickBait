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

    @Test func lettersStartOnTheFirstWeekday() {
        #expect(MonthGrid.letters(calendar: calendar(firstWeekday: 2)) == ["M", "T", "W", "T", "F", "S", "S"])
    }
}
