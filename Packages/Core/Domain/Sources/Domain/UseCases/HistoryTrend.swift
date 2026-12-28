import Foundation

/// The recorded months as a series, oldest first, with simple averages.
public struct HistoryTrend: Equatable, Sendable {
    public struct Point: Identifiable, Equatable, Sendable {
        /// The record's id.
        public let id: UUID
        public let month: Date
        public let income: Decimal
        public let expenses: Decimal
        public let savings: Decimal
        public let remainingMoney: Decimal
        public let transfersExecuted: Bool
    }

    /// A trend needs at least two months to compare.
    public static let minimumMonthsForTrend = 2

    public let points: [Point]

    public init(history: MonthlyHistory) {
        points = history.records.reversed().map { record in
            Point(
                id: record.id,
                month: record.midMonth,
                income: record.income,
                expenses: record.totalExpenses,
                savings: record.totalSavings,
                remainingMoney: record.remainingMoney,
                transfersExecuted: record.transfersExecuted
            )
        }
    }

    public var hasTrend: Bool { points.count >= Self.minimumMonthsForTrend }

    /// The newest `count` points, still oldest first.
    public func recent(_ count: Int) -> [Point] {
        Array(points.suffix(count))
    }

    public var totalSaved: Decimal {
        points.reduce(0) { $0 + $1.savings }
    }

    /// Average monthly savings in whole cents; nil without records.
    public var averageSavings: Decimal? {
        guard !points.isEmpty else { return nil }
        return (totalSaved / Decimal(points.count)).roundedToCents
    }

    /// Savings as a share of income across all months; nil without income.
    public var savingsRate: Double? {
        let totalIncome = points.reduce(0) { $0 + $1.income }
        guard totalIncome > 0 else { return nil }
        return NSDecimalNumber(decimal: totalSaved / totalIncome).doubleValue
    }
}
