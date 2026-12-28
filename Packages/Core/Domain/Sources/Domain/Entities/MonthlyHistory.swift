import Foundation

/// Every month planned with New Month, newest first. At most one record per calendar month.
public struct MonthlyHistory: Equatable, Sendable {
    public let records: [MonthlyPlanRecord]

    public init(_ records: [MonthlyPlanRecord] = []) {
        self.records = records.sorted { $0.month > $1.month }
    }

    public var isEmpty: Bool { records.isEmpty }

    /// The record for the calendar month containing `date`.
    public func record(for date: Date, calendar: Calendar = .current) -> MonthlyPlanRecord? {
        records.first { calendar.isDate($0.midMonth, equalTo: date, toGranularity: .month) }
    }

    /// The newest record from a month before the one containing `date`.
    public func latest(before date: Date, calendar: Calendar = .current) -> MonthlyPlanRecord? {
        let monthStart = Self.monthStart(of: date, calendar: calendar)
        return records.first { $0.midMonth < monthStart }
    }

    /// The first instant of the month containing `date`; the `month` a record is stored under.
    public static func monthStart(of date: Date, calendar: Calendar = .current) -> Date {
        calendar.dateInterval(of: .month, for: date)?.start ?? date
    }
}
