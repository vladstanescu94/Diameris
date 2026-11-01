import Foundation
import Testing
import Domain
@testable import Insights

@MainActor
struct InsightsViewModelTests {
    /// 2026-11-14 in Bucharest.
    private let now = date("2026-11-14")

    @Test func `Nothing is shown before data arrives`() {
        #expect(InsightsViewModel().hasData == false)
    }

    @Test func `Loading computes where the user stands from enabled expenses`() throws {
        let viewModel = InsightsViewModel()

        viewModel.load(Fixture.input(), now: now, calendar: .bucharest)

        #expect(viewModel.hasData)
        let standing = try #require(viewModel.standing)
        #expect(standing.cushion == 30000, "Emergency + savings, not primary")
        #expect(standing.monthlyExpenses == 4100, "Rent + food + 1200/12 insurance; the gym is switched off")
        // 10000 − 4100 = 5900 left, 25% = 1475 a month; 5000 to go → 4 months.
        #expect(standing.emergencyFund.monthsToTarget == 4)
    }

    @Test func `Annual bills come with their due month`() {
        let viewModel = InsightsViewModel()

        viewModel.load(Fixture.input(), now: now, calendar: .bucharest)

        #expect(viewModel.bills.dated.map(\.name) == ["Insurance"])
        #expect(viewModel.bills.dated.first?.monthsUntilDue == 4)
        #expect(viewModel.bills.paidFromPrimary.map(\.name) == ["Insurance"])
    }

    @Test func `A planned month moves the next contribution to the following month`() {
        let viewModel = InsightsViewModel()
        let history = MonthlyHistory([Fixture.record(month: date("2026-11-01"), savings: 1475)])

        viewModel.load(Fixture.input(history: history), now: now, calendar: .bucharest)

        #expect(viewModel.nextContributionMonth == date("2026-12-01"))
        #expect(viewModel.trend.points.count == 1)
        #expect(viewModel.trend.hasTrend == false)
    }

    @Test func `Clearing hides the insights`() {
        let viewModel = InsightsViewModel()
        viewModel.load(Fixture.input(), now: now, calendar: .bucharest)

        viewModel.clear()

        #expect(viewModel.hasData == false)
    }
}
