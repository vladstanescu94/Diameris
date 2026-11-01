import Foundation
import Testing
@testable import Domain

struct PublicHolidaysTests {

    // MARK: - Orthodox Easter

    @Test(arguments: [
        (2023, CalendarDay(year: 2023, month: 4, day: 16)),
        (2024, CalendarDay(year: 2024, month: 5, day: 5)),
        (2025, CalendarDay(year: 2025, month: 4, day: 20)),
        (2026, CalendarDay(year: 2026, month: 4, day: 12)),
        (2027, CalendarDay(year: 2027, month: 5, day: 2)),
        (2028, CalendarDay(year: 2028, month: 4, day: 16))
    ])
    func `Orthodox Easter falls on the published date`(year: Int, expected: CalendarDay) {
        #expect(OrthodoxEaster.sunday(in: year) == expected)
    }

    // MARK: - Romanian holidays

    @Test func `2026 has the fixed holidays and the ones that follow Easter`() {
        let days = PublicHolidays.romania.days(in: 2026)

        let expected: [CalendarDay] = [
            .init(year: 2026, month: 1, day: 1), .init(year: 2026, month: 1, day: 2),
            .init(year: 2026, month: 1, day: 6), .init(year: 2026, month: 1, day: 7),
            .init(year: 2026, month: 1, day: 24),
            .init(year: 2026, month: 4, day: 10), .init(year: 2026, month: 4, day: 12), .init(year: 2026, month: 4, day: 13),
            .init(year: 2026, month: 5, day: 1),
            .init(year: 2026, month: 5, day: 31), .init(year: 2026, month: 6, day: 1),
            .init(year: 2026, month: 8, day: 15),
            .init(year: 2026, month: 11, day: 30), .init(year: 2026, month: 12, day: 1),
            .init(year: 2026, month: 12, day: 25), .init(year: 2026, month: 12, day: 26)
        ]
        #expect(days == Set(expected), "Rusalii Monday is 1 June in 2026, which is already a holiday")
    }

    @Test func `Bobotează and Sfântul Ioan are holidays only from 2024`() {
        let jan6 = { (year: Int) in PublicHolidays.romania.days(in: year).contains(CalendarDay(year: year, month: 1, day: 6)) }
        #expect(jan6(2023) == false)
        #expect(jan6(2024))
    }

    @Test func `Rusalii can fall in the next month`() {
        // Easter 2027 is 2 May, so Rusalii is 20 June and its Monday 21 June.
        let days = PublicHolidays.romania.days(in: 2027)
        #expect(days.contains(CalendarDay(year: 2027, month: 6, day: 20)))
        #expect(days.contains(CalendarDay(year: 2027, month: 6, day: 21)))
        #expect(days.contains(CalendarDay(year: 2027, month: 4, day: 30)), "Good Friday")
    }

    @Test func `Adding days crosses month and year ends`() {
        #expect(CalendarDay(year: 2026, month: 12, day: 31).adding(days: 1) == CalendarDay(year: 2027, month: 1, day: 1))
        #expect(CalendarDay(year: 2028, month: 3, day: 1).adding(days: -1) == CalendarDay(year: 2028, month: 2, day: 29))
    }
}
