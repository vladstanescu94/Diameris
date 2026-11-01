import Foundation
import Testing
@testable import Domain

struct PaydayScheduleTests {

    private func schedule(_ workingDay: Int = 5, holidays: PublicHolidays = .romania) throws -> PaydaySchedule {
        try #require(PaydaySchedule(workingDay: workingDay, holidays: holidays, calendar: .bucharest))
    }

    /// `day` ("yyyy-MM-dd") at `hour`:`minute` in Bucharest.
    private func time(_ day: String, _ hour: Int, _ minute: Int = 0) throws -> Date {
        try #require(Calendar.bucharest.date(bySettingHour: hour, minute: minute, second: 0, of: try date(day)))
    }

    // MARK: - Settings

    @Test(arguments: [nil, 0, -3, 11, 31])
    func `Working days outside 1–10 mean no payday`(day: Int?) {
        #expect(PaydaySchedule(workingDay: day, calendar: .bucharest) == nil)
        #expect(PaydaySettings(workingDay: day).workingDay == nil)
    }

    @Test func `Turning the payday on starts at the 5th working day, off also turns the reminder off`() {
        var settings = PaydaySettings()
        settings.isSet = true
        #expect(settings.workingDay == 5)

        settings.reminderEnabled = true
        settings.isSet = false
        #expect(settings == PaydaySettings())
    }

    @Test func `The working day can only be set to 1–10`() {
        var settings = PaydaySettings(workingDay: 5)
        settings.workingDayOrDefault = 12
        #expect(settings.workingDay == 10)
        settings.workingDayOrDefault = 0
        #expect(settings.workingDay == 1)
    }

    // MARK: - Nth working day

    @Test(arguments: [
        (5, "2026-01-13", "1, 2, 6 and 7 January are holidays"),
        (5, "2026-05-08", "1 May is a holiday"),
        (5, "2026-11-06", "A plain month"),
        (5, "2026-12-08", "1 December is a holiday"),
        (5, "2025-11-07", "Starts on a Saturday"),
        (8, "2026-04-14", "Good Friday (10th) and Easter Monday (13th)"),
        (1, "2027-01-04", "New Year on Friday, then the weekend"),
        (10, "2026-02-13", "Tenth working day")
    ])
    func `Payday is the Nth working day, skipping weekends and holidays`(
        workingDay: Int, expected: String, reason: String
    ) throws {
        let payday = try schedule(workingDay).payday(inMonthOf: date(String(expected.prefix(8)) + "01"))
        #expect(try payday == date(expected), "\(reason)")
    }

    @Test func `Without holidays the 5th working day of January 2026 is the 7th`() throws {
        #expect(try schedule(holidays: .none).payday(inMonthOf: date("2026-01-01")) == date("2026-01-07"))
    }

    @Test func `Weekends and holidays aren't working days`() throws {
        let schedule = try schedule()
        #expect(try schedule.isWorkingDay(date("2026-11-06")))
        #expect(try schedule.isWorkingDay(date("2026-11-07")) == false, "Saturday")
        #expect(try schedule.isWorkingDay(date("2026-11-30")) == false, "Sfântul Andrei")
    }

    // MARK: - Pay cycle

    @Test func `Before this month's payday, it's the next one`() throws {
        let schedule = try schedule()
        let now = try time("2026-11-03", 15, 30)

        #expect(try schedule.status(on: now, monthIsPlanned: false) == .upcoming(date("2026-11-06")))
        #expect(try schedule.daysLeft(from: now, until: date("2026-11-06")) == 3, "3rd, 4th and 5th")
    }

    @Test(arguments: ["2026-11-06", "2026-11-20"])
    func `On or after the estimated payday of an unplanned month, pay may have landed`(day: String) throws {
        let status = try schedule().status(on: time(day, 12), monthIsPlanned: false)
        #expect(try status == .mayHaveLanded(date("2026-11-06")))
    }

    @Test(arguments: ["2026-11-03", "2026-11-20"])
    func `Once the month is planned, the next payday is next month's, even if pay came early`(day: String) throws {
        let status = try schedule().status(on: time(day, 12), monthIsPlanned: true)
        #expect(try status == .upcoming(date("2026-12-08")))
    }

    @Test func `Days left never drop to zero and count calendar days across a DST change`() throws {
        let schedule = try schedule()
        // Bucharest leaves summer time on 25 October 2026.
        #expect(try schedule.daysLeft(from: time("2026-10-20", 12), until: date("2026-11-06")) == 17)
        #expect(try schedule.daysLeft(from: time("2026-11-06", 12), until: date("2026-11-06")) == 1)
    }

    @Test func `The next payday is today's on payday, then next month's`() throws {
        let schedule = try schedule()
        #expect(try schedule.nextPayday(onOrAfter: time("2026-11-06", 18)) == date("2026-11-06"))
        #expect(try schedule.nextPayday(onOrAfter: time("2026-11-07", 9)) == date("2026-12-08"))
    }

    // MARK: - Reminder dates

    @Test func `Reminders fall on each month's estimated payday at the given hour`() throws {
        let dates = try schedule().reminderDates(after: time("2026-11-03", 12), count: 3, hour: 9)
        #expect(try dates == [time("2026-11-06", 9), time("2026-12-08", 9), time("2027-01-12", 9)])
    }

    @Test func `A month that's already planned gets no reminder`() throws {
        let november = try date("2026-11-01")
        let dates = try schedule().reminderDates(after: time("2026-11-03", 12), count: 3, hour: 9) { month in
            Calendar.bucharest.isDate(month, equalTo: november, toGranularity: .month)
        }
        #expect(try dates == [time("2026-12-08", 9), time("2027-01-12", 9), time("2027-02-05", 9)])
    }

    @Test func `Today's reminder is included only while its time is still ahead`() throws {
        let schedule = try schedule()
        #expect(try schedule.reminderDates(after: time("2026-11-06", 8), count: 1, hour: 9) == [time("2026-11-06", 9)])
        #expect(try schedule.reminderDates(after: time("2026-11-06", 10), count: 1, hour: 9) == [time("2026-12-08", 9)])
    }

    @Test func `A year of reminders has one per month`() throws {
        let dates = try schedule().reminderDates(after: time("2026-11-20", 12), count: 12, hour: 9)
        #expect(dates.count == 12)
        #expect(try dates.first == time("2026-12-08", 9))
        #expect(Set(dates.map { Calendar.bucharest.component(.month, from: $0) }).count == 12)
    }

    @Test func `No reminders are asked for, none are returned`() throws {
        #expect(try schedule().reminderDates(after: time("2026-11-03", 12), count: 0, hour: 9).isEmpty)
    }
}
