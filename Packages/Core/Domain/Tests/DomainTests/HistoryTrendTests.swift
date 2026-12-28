import Foundation
import Testing
@testable import Domain

struct HistoryTrendTests {
    private func record(_ month: String, income: Decimal, savings: Decimal, executed: Bool = true) throws -> MonthlyPlanRecord {
        MonthlyPlanRecord(
            month: try date(month),
            income: income,
            totalExpenses: 4000,
            totalSavings: savings,
            remainingMoney: income - 4000 - savings,
            remainingDestination: .primary,
            transfersExecuted: executed,
            plannedAt: try date(month),
            accounts: []
        )
    }

    @Test func `Points run oldest first with the record's numbers`() throws {
        let history = MonthlyHistory([
            try record("2026-11-01", income: 10000, savings: 2000, executed: false),
            try record("2026-09-01", income: 8000, savings: 1000),
            try record("2026-10-01", income: 9000, savings: 1500),
        ])

        let trend = HistoryTrend(history: history)

        #expect(trend.points.map(\.income) == [8000, 9000, 10000])
        #expect(trend.points.map(\.remainingMoney) == [3000, 3500, 4000])
        #expect(trend.points.map(\.transfersExecuted) == [true, true, false])
        #expect(trend.recent(2).map(\.income) == [9000, 10000])
        #expect(trend.hasTrend)
    }

    @Test func `Averages cover every recorded month`() throws {
        let trend = HistoryTrend(history: MonthlyHistory([
            try record("2026-09-01", income: 8000, savings: 1000),
            try record("2026-10-01", income: 9000, savings: 1500),
            try record("2026-11-01", income: 10000, savings: 2000),
        ]))

        #expect(trend.totalSaved == 4500)
        #expect(trend.averageSavings == 1500)
        let rate = try #require(trend.savingsRate)
        #expect(abs(rate - 4500.0 / 27000.0) < 0.0001)
    }

    @Test func `One month is not a trend, and no months have no average`() throws {
        #expect(HistoryTrend(history: MonthlyHistory([try record("2026-11-01", income: 10000, savings: 2000)])).hasTrend == false)
        #expect(HistoryTrend(history: MonthlyHistory()).averageSavings == nil)
        #expect(HistoryTrend(history: MonthlyHistory()).savingsRate == nil)
    }
}
