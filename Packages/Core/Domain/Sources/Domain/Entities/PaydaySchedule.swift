import Foundation

/// The user's payday settings as stored on the profile.
public struct PaydaySettings: Equatable, Sendable {
    /// Payday is the Nth working day of the month (1–10); nil when the user hasn't set it.
    public var workingDay: Int?
    public var reminderEnabled: Bool

    public init(workingDay: Int? = nil, reminderEnabled: Bool = false) {
        self.workingDay = PaydaySchedule.sanitizedWorkingDay(workingDay)
        self.reminderEnabled = reminderEnabled
    }

    /// Turning it on starts at `PaydaySchedule.defaultWorkingDay`; turning it off also turns the
    /// reminder off.
    public var isSet: Bool {
        get { workingDay != nil }
        set {
            if newValue {
                workingDay = workingDay ?? PaydaySchedule.defaultWorkingDay
            } else {
                workingDay = nil
                reminderEnabled = false
            }
        }
    }

    /// The working day, or the default while none is set; writes are clamped to 1–10.
    public var workingDayOrDefault: Int {
        get { workingDay ?? PaydaySchedule.defaultWorkingDay }
        set { workingDay = min(max(newValue, PaydaySchedule.workingDays.lowerBound), PaydaySchedule.workingDays.upperBound) }
    }

    public var schedule: PaydaySchedule? {
        PaydaySchedule(workingDay: workingDay)
    }
}

/// An estimated payday: the Nth working day of the month, where working days are Monday to
/// Friday minus public holidays. It's an estimate (pay can land a day early or late), so every
/// caller treats it as "probably". Dates returned are the start of a day in `calendar`.
public struct PaydaySchedule: Sendable {
    public static let workingDays = 1...10
    public static let defaultWorkingDay = 5

    public let workingDay: Int
    public let holidays: PublicHolidays
    public let calendar: Calendar

    /// Nil when `workingDay` is nil or outside 1–10.
    public init?(workingDay: Int?, holidays: PublicHolidays = .romania, calendar: Calendar = .current) {
        guard let workingDay = Self.sanitizedWorkingDay(workingDay) else { return nil }
        self.workingDay = workingDay
        self.holidays = holidays
        self.calendar = calendar
    }

    public static func sanitizedWorkingDay(_ day: Int?) -> Int? {
        guard let day, workingDays.contains(day) else { return nil }
        return day
    }

    // MARK: - Working days

    public func isWorkingDay(_ date: Date) -> Bool {
        isWorkingDay(date, holidays: holidays.days(in: calendar.component(.year, from: date)))
    }

    private func isWorkingDay(_ date: Date, holidays: Set<CalendarDay>) -> Bool {
        !calendar.isDateInWeekend(date) && !holidays.contains(CalendarDay(date, calendar: calendar))
    }

    /// The estimated payday in the month containing `date`. Every month has at least 10
    /// working days, so the fallback (the month's last working day) is only a safety net.
    public func payday(inMonthOf date: Date) -> Date {
        let monthStart = MonthlyHistory.monthStart(of: date, calendar: calendar)
        let holidayDays = holidays.days(in: calendar.component(.year, from: monthStart))
        let daysInMonth = calendar.range(of: .day, in: .month, for: monthStart)?.count ?? 0

        var found = 0
        var lastWorkingDay = monthStart
        for offset in 0..<daysInMonth {
            guard let day = calendar.date(byAdding: .day, value: offset, to: monthStart),
                  isWorkingDay(day, holidays: holidayDays) else { continue }
            found += 1
            lastWorkingDay = day
            if found == workingDay {
                return day
            }
        }
        return lastWorkingDay
    }

    /// This month's estimated payday if it is today or later, otherwise next month's.
    public func nextPayday(onOrAfter date: Date) -> Date {
        let today = calendar.startOfDay(for: date)
        let thisMonth = payday(inMonthOf: today)
        return thisMonth >= today ? thisMonth : payday(inMonthOf: month(offset: 1, from: today))
    }

    // MARK: - Pay cycle

    public enum Status: Equatable, Sendable {
        /// Money is expected on `Date` (start of day).
        case upcoming(Date)
        /// This month's estimated payday is today or past and the month isn't planned yet, so
        /// the salary has probably arrived.
        case mayHaveLanded(Date)
    }

    /// Once the month is planned the salary has arrived, so the next payday is next month's,
    /// even if this month's estimate is still ahead (pay came early). Until then, this month's
    /// estimate is the next one, or has probably landed if it's today or past.
    public func status(on date: Date, monthIsPlanned: Bool) -> Status {
        let today = calendar.startOfDay(for: date)
        guard !monthIsPlanned else {
            return .upcoming(payday(inMonthOf: month(offset: 1, from: today)))
        }
        let thisMonth = payday(inMonthOf: today)
        return thisMonth > today ? .upcoming(thisMonth) : .mayHaveLanded(thisMonth)
    }

    /// Days from today up to (not including) `payday`, today counted. Never 0.
    public func daysLeft(from date: Date, until payday: Date) -> Int {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: payday).day ?? 1
        return max(1, days)
    }

    // MARK: - Reminders

    /// The next `count` estimated paydays at `hour`:00 that are still ahead of `date`, skipping
    /// months `isPlanned` says were already planned (the salary arrived early).
    public func reminderDates(
        after date: Date,
        count: Int,
        hour: Int,
        skippingMonth isPlanned: (Date) -> Bool = { _ in false }
    ) -> [Date] {
        guard count > 0 else { return [] }
        // Two extra months cover a skipped month and today's reminder time having passed.
        return (0...(count + 1))
            .map { month(offset: $0, from: date) }
            .filter { !isPlanned($0) }
            .compactMap { calendar.date(bySettingHour: hour, minute: 0, second: 0, of: payday(inMonthOf: $0)) }
            .filter { $0 > date }
            .prefix(count)
            .map(\.self)
    }

    private func month(offset: Int, from date: Date) -> Date {
        let start = MonthlyHistory.monthStart(of: date, calendar: calendar)
        return calendar.date(byAdding: .month, value: offset, to: start) ?? start
    }
}
