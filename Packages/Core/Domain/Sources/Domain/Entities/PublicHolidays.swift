import Foundation

/// A day on the calendar, independent of time zones.
public struct CalendarDay: Hashable, Comparable, Sendable, CustomStringConvertible {
    public let year: Int
    public let month: Int
    public let day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    public init(_ date: Date, calendar: Calendar) {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: components.year ?? 0, month: components.month ?? 0, day: components.day ?? 0)
    }

    /// The day `days` later (earlier when negative), across month and year ends.
    public func adding(days: Int) -> CalendarDay {
        let calendar = Self.utcGregorian
        guard let start = calendar.date(from: DateComponents(year: year, month: month, day: day)),
              let moved = calendar.date(byAdding: .day, value: days, to: start) else { return self }
        return CalendarDay(moved, calendar: calendar)
    }

    public static func < (lhs: CalendarDay, rhs: CalendarDay) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    public var description: String {
        "\(year)-\(month)-\(day)"
    }

    /// Day arithmetic in UTC, so no daylight-saving change can skip or repeat a day.
    private static let utcGregorian: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? calendar.timeZone
        return calendar
    }()
}

/// Public (non-working) holidays that move the estimated payday. Update `romania` when the law
/// changes: a fixed date with the first year it applies, or a day counted from Orthodox Easter.
public struct PublicHolidays: Sendable {
    public struct FixedDate: Sendable {
        public let month: Int
        public let day: Int
        /// The first year the holiday applies; nil = every year.
        public let sinceYear: Int?

        public init(month: Int, day: Int, sinceYear: Int? = nil) {
            self.month = month
            self.day = day
            self.sinceYear = sinceYear
        }
    }

    public let fixedDates: [FixedDate]
    /// Days from Orthodox Easter Sunday.
    public let orthodoxEasterOffsets: [Int]

    public init(fixedDates: [FixedDate], orthodoxEasterOffsets: [Int]) {
        self.fixedDates = fixedDates
        self.orthodoxEasterOffsets = orthodoxEasterOffsets
    }

    /// Romania's non-working public holidays (Codul muncii, art. 139).
    public static let romania = PublicHolidays(
        fixedDates: [
            FixedDate(month: 1, day: 1),
            FixedDate(month: 1, day: 2),
            FixedDate(month: 1, day: 6, sinceYear: 2024),   // Bobotează
            FixedDate(month: 1, day: 7, sinceYear: 2024),   // Sfântul Ioan
            FixedDate(month: 1, day: 24),
            FixedDate(month: 5, day: 1),
            FixedDate(month: 6, day: 1),
            FixedDate(month: 8, day: 15),
            FixedDate(month: 11, day: 30),
            FixedDate(month: 12, day: 1),
            FixedDate(month: 12, day: 25),
            FixedDate(month: 12, day: 26)
        ],
        // Good Friday, Easter Sunday, Easter Monday, Rusalii (Pentecost) and the Monday after.
        orthodoxEasterOffsets: [-2, 0, 1, 49, 50]
    )

    public static let none = PublicHolidays(fixedDates: [], orthodoxEasterOffsets: [])

    public func days(in year: Int) -> Set<CalendarDay> {
        var days = Set(fixedDates
            .filter { $0.sinceYear.map { year >= $0 } ?? true }
            .map { CalendarDay(year: year, month: $0.month, day: $0.day) })
        if !orthodoxEasterOffsets.isEmpty {
            let easter = OrthodoxEaster.sunday(in: year)
            days.formUnion(orthodoxEasterOffsets.map { easter.adding(days: $0) })
        }
        return days
    }
}

/// Orthodox Easter Sunday, on the Gregorian calendar.
public enum OrthodoxEaster {
    /// Meeus's Julian algorithm, then shifted from the Julian to the Gregorian calendar.
    public static func sunday(in year: Int) -> CalendarDay {
        let a = year % 4
        let b = year % 7
        let c = year % 19
        let d = (19 * c + 15) % 30
        let e = (2 * a + 4 * b - d + 34) % 7
        let month = (d + e + 114) / 31
        let day = (d + e + 114) % 31 + 1
        // 13 days for 1900–2099; the general rule keeps other centuries right too.
        let julianToGregorian = year / 100 - year / 400 - 2
        return CalendarDay(year: year, month: month, day: day).adding(days: julianToGregorian)
    }
}
