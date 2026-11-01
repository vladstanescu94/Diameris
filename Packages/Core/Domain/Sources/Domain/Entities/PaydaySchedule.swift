import Foundation

/// The user's payday settings as stored on the profile.
public struct PaydaySettings: Equatable, Sendable {
    /// 1–31; nil when the user hasn't set a payday.
    public var day: Int?
    public var reminderEnabled: Bool

    public init(day: Int? = nil, reminderEnabled: Bool = false) {
        self.day = PaydaySchedule.sanitizedDay(day)
        self.reminderEnabled = reminderEnabled
    }

    public var schedule: PaydaySchedule? {
        PaydaySchedule(day: day)
    }
}

/// Payday as a day of the month. A day the month doesn't have is clamped to its last day
/// (31 → 30 November, 28 or 29 February), because salaries are paid in every month.
/// Every date returned is the start of a day in `calendar`.
public struct PaydaySchedule: Equatable, Sendable {
    public static let validDays = 1...31

    public let day: Int
    public let calendar: Calendar

    /// Nil when `day` is nil or outside 1–31.
    public init?(day: Int?, calendar: Calendar = .current) {
        guard let day = Self.sanitizedDay(day) else { return nil }
        self.day = day
        self.calendar = calendar
    }

    /// `day` when it is a valid day of the month, otherwise nil.
    public static func sanitizedDay(_ day: Int?) -> Int? {
        guard let day, validDays.contains(day) else { return nil }
        return day
    }

    /// Payday in the month containing `date`.
    public func payday(inMonthOf date: Date) -> Date {
        let monthStart = MonthlyHistory.monthStart(of: date, calendar: calendar)
        let daysInMonth = calendar.range(of: .day, in: .month, for: monthStart)?.count ?? day
        return calendar.date(byAdding: .day, value: min(day, daysInMonth) - 1, to: monthStart) ?? monthStart
    }

    public func isPayday(_ date: Date) -> Bool {
        calendar.isDate(payday(inMonthOf: date), inSameDayAs: date)
    }

    /// The first payday after the day containing `date`; on payday itself, next month's.
    public func nextPayday(after date: Date) -> Date {
        let today = calendar.startOfDay(for: date)
        let thisMonth = payday(inMonthOf: today)
        if thisMonth > today {
            return thisMonth
        }
        return payday(inMonthOf: month(offset: 1, from: today))
    }

    /// Days left before the next payday, counting today: 1 on the day before payday, a whole
    /// month on payday itself. Never 0, so it is safe to divide by.
    public func daysLeft(from date: Date) -> Int {
        let today = calendar.startOfDay(for: date)
        let days = calendar.dateComponents([.day], from: today, to: nextPayday(after: date)).day ?? 1
        return max(1, days)
    }

    /// The next `count` paydays at `hour`:00 that are still ahead of `date`. Today's payday is
    /// included while its reminder time hasn't passed.
    public func reminderDates(after date: Date, count: Int, hour: Int) -> [Date] {
        guard count > 0 else { return [] }
        // One extra month covers today's payday whose reminder time already passed.
        return (0...count)
            .compactMap { offset in
                let payday = payday(inMonthOf: month(offset: offset, from: date))
                return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: payday)
            }
            .filter { $0 > date }
            .prefix(count)
            .map(\.self)
    }

    private func month(offset: Int, from date: Date) -> Date {
        let start = MonthlyHistory.monthStart(of: date, calendar: calendar)
        return calendar.date(byAdding: .month, value: offset, to: start) ?? start
    }
}
