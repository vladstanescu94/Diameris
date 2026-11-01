import Foundation
import Testing
@testable import Domain

struct PaydayScheduleTests {

    private func schedule(_ day: Int) throws -> PaydaySchedule {
        try #require(PaydaySchedule(day: day, calendar: .bucharest))
    }

    /// `day` ("yyyy-MM-dd") at `hour`:`minute` in Bucharest.
    private func time(_ day: String, _ hour: Int, _ minute: Int = 0) throws -> Date {
        try #require(Calendar.bucharest.date(bySettingHour: hour, minute: minute, second: 0, of: try date(day)))
    }

    // MARK: - Valid days

    @Test(arguments: [nil, 0, -3, 32, 100])
    func `Days outside 1–31 mean no payday`(day: Int?) {
        #expect(PaydaySchedule(day: day, calendar: .bucharest) == nil)
        #expect(PaydaySettings(day: day).day == nil)
    }

    @Test(arguments: [1, 15, 31])
    func `Days 1–31 are kept`(day: Int) {
        #expect(PaydaySchedule(day: day, calendar: .bucharest)?.day == day)
    }

    // MARK: - Clamping

    @Test(arguments: [
        ("2026-11-05", "2026-11-30"),
        ("2027-02-10", "2027-02-28"),
        ("2028-02-10", "2028-02-29"),
        ("2026-12-01", "2026-12-31")
    ])
    func `Payday 31 falls on the last day of a shorter month`(inMonth: String, expected: String) throws {
        #expect(try schedule(31).payday(inMonthOf: date(inMonth)) == date(expected))
    }

    @Test func `Payday 30 falls on 28 February`() throws {
        #expect(try schedule(30).payday(inMonthOf: date("2027-02-01")) == date("2027-02-28"))
    }

    // MARK: - Next payday and days left

    @Test func `Before payday, the next payday is this month's`() throws {
        let now = try time("2026-11-03", 15, 30)
        #expect(try schedule(10).nextPayday(after: now) == date("2026-11-10"))
        #expect(try schedule(10).daysLeft(from: now) == 7, "3rd to 9th November, today included")
    }

    @Test func `On payday, the next payday is next month's and the whole month is left`() throws {
        let now = try time("2026-11-10", 8)
        #expect(try schedule(10).isPayday(now))
        #expect(try schedule(10).nextPayday(after: now) == date("2026-12-10"))
        #expect(try schedule(10).daysLeft(from: now) == 30)
    }

    @Test func `The day before payday has one day left`() throws {
        #expect(try schedule(10).daysLeft(from: time("2026-11-09", 23, 59)) == 1)
    }

    @Test func `After payday, the next one is next month's`() throws {
        let now = try time("2026-11-20", 12)
        #expect(try schedule(10).nextPayday(after: now) == date("2026-12-10"))
        #expect(try schedule(10).daysLeft(from: now) == 20)
    }

    @Test func `Days left are counted in calendar days across a DST change`() throws {
        // Bucharest leaves summer time on 25 October 2026.
        #expect(try schedule(1).daysLeft(from: time("2026-10-20", 12)) == 12)
    }

    @Test func `Payday 31 in a short month: the last day is payday, then next month's last day`() throws {
        let lastOfFebruary = try time("2027-02-28", 12)
        #expect(try schedule(31).isPayday(lastOfFebruary))
        #expect(try schedule(31).nextPayday(after: lastOfFebruary) == date("2027-03-31"))
        #expect(try schedule(31).nextPayday(after: time("2027-02-27", 12)) == date("2027-02-28"))
    }

    // MARK: - Reminder dates

    @Test func `Reminders are one per month at the given hour, clamped in short months`() throws {
        let dates = try schedule(31).reminderDates(after: time("2026-11-03", 12), count: 4, hour: 9)
        #expect(try dates == [
            time("2026-11-30", 9),
            time("2026-12-31", 9),
            time("2027-01-31", 9),
            time("2027-02-28", 9)
        ])
    }

    @Test func `Today's reminder is included while its time is still ahead`() throws {
        let dates = try schedule(10).reminderDates(after: time("2026-11-10", 8), count: 2, hour: 9)
        #expect(try dates == [time("2026-11-10", 9), time("2026-12-10", 9)])
    }

    @Test func `Today's reminder is skipped once its time has passed`() throws {
        let dates = try schedule(10).reminderDates(after: time("2026-11-10", 9, 1), count: 2, hour: 9)
        #expect(try dates == [time("2026-12-10", 9), time("2027-01-10", 9)])
    }

    @Test func `A year of reminders crosses into the next year`() throws {
        let dates = try schedule(15).reminderDates(after: time("2026-11-20", 12), count: 12, hour: 9)
        #expect(dates.count == 12)
        #expect(try dates.first == time("2026-12-15", 9))
        #expect(try dates.last == time("2027-11-15", 9))
    }

    @Test func `No reminders are asked for, none are returned`() throws {
        #expect(try schedule(10).reminderDates(after: time("2026-11-03", 12), count: 0, hour: 9).isEmpty)
    }
}
