import Foundation
import Testing
@testable import Dashboard
import Domain

/// The estimate itself is tested in Domain (`SpendingAllowanceTests`, `PaydayScheduleTests`);
/// these check that the Dashboard feeds it this month's plan and the payday, and words the
/// result as an estimate. `.testNow` is Saturday 14 November 2026; with payday on the 5th
/// working day, November's was Friday the 6th and December's is Tuesday the 8th.
@MainActor
struct SpendingAllowanceCardTests {

    private func makeDashboard(destination: RemainingMoneyDestination = .personal, payday: Int? = 5) -> DashboardViewModel {
        let vm = DashboardViewModel()
        vm.monthlyIncome = 10000
        vm.savingsPercentage = 0.25
        vm.remainingMoneyDestination = destination
        vm.paydayWorkingDay = payday
        vm.accounts = [
            .fixture(name: "Primary", type: .primary, isPrimary: true),
            .fixture(name: "Savings", type: .savings, isPrimarySavings: true),
            .fixture(name: "Personal", type: .personal)
        ]
        vm.expenses = [.fixture(name: "Rent", amount: 2000)]
        return vm
    }

    private func november(remainingMoney: Decimal = 600, destination: RemainingMoneyDestination = .personal) throws -> MonthlyPlanRecord {
        MonthlyPlanRecord(
            month: try date("2026-11-01"), income: 10000, totalExpenses: 2000, totalSavings: 10000 - 2000 - remainingMoney,
            remainingMoney: remainingMoney, remainingDestination: destination, transfersExecuted: true,
            plannedAt: try date("2026-11-06"), accounts: []
        )
    }

    @Test func `A planned month uses its saved plan and runs to next month's estimated payday`() throws {
        let dashboard = makeDashboard()
        dashboard.monthlyHistory = MonthlyHistory([try november(remainingMoney: 2400)])

        let allowance = dashboard.spendingAllowance(now: .testNow, calendar: .bucharest)

        #expect(allowance.spendable == 2400)
        #expect(allowance.isFromRecordedPlan)
        let until = try #require(allowance.untilPayday)
        #expect(try until.nextPayday == date("2026-12-08"))
        #expect(until.daysLeft == 24, "14 November to 7 December")
        #expect(until.perDay == 100)
        #expect(try until.cycleStart == date("2026-11-06"))
    }

    @Test func `An unplanned month past its estimated payday asks to plan the month`() throws {
        let allowance = makeDashboard().spendingAllowance(now: .testNow, calendar: .bucharest)

        #expect(try allowance.timing == .paydayMayHaveLanded(estimatedPayday: date("2026-11-06")))
        #expect(allowance.spendable == liveRemainingMoney, "The live plan's remaining money")

        let text = SafeToSpendText(allowance: allowance, currency: .ron)
        #expect(text.headline == "Payday may have landed: plan this month")
        #expect(text.detail.hasPrefix("Estimated payday:"))
    }

    @Test func `Before the estimated payday last month's plan is spread over the days left`() throws {
        let dashboard = makeDashboard()
        let october = MonthlyPlanRecord(
            month: try date("2026-10-01"), income: 10000, totalExpenses: 2000, totalSavings: 7100,
            remainingMoney: 900, remainingDestination: .personal, transfersExecuted: true,
            plannedAt: try date("2026-10-07"), accounts: []
        )
        dashboard.monthlyHistory = MonthlyHistory([october])

        let allowance = dashboard.spendingAllowance(now: try thirdOfNovember(), calendar: .bucharest)

        #expect(allowance.isFromRecordedPlan)
        #expect(allowance.untilPayday?.daysLeft == 3)
        #expect(allowance.untilPayday?.perDay == 300, "October's 900 over the 3rd, 4th and 5th, not November's 6000")
    }

    @Test func `Before the estimated payday with no plan for last month, the card waits for payday`() throws {
        let allowance = makeDashboard().spendingAllowance(now: try thirdOfNovember(), calendar: .bucharest)

        #expect(try allowance.timing == .waitingForPayday(estimatedPayday: date("2026-11-06")))

        let text = SafeToSpendText(allowance: allowance, currency: .ron)
        #expect(text.headline == "Your daily estimate starts on payday")
        #expect(text.detail.hasPrefix("Estimated payday:"))
        #expect(text.accessibilityLabel.hasPrefix(text.headline))
    }

    private func thirdOfNovember() throws -> Date {
        try #require(Calendar.bucharest.date(bySettingHour: 12, minute: 0, second: 0, of: try date("2026-11-03")))
    }

    @Test func `The card says "about" and the per-day amount, with days left and the monthly total`() throws {
        let dashboard = makeDashboard()
        dashboard.monthlyHistory = MonthlyHistory([try november(remainingMoney: 2400)])

        let text = SafeToSpendText(allowance: dashboard.spendingAllowance(now: .testNow, calendar: .bucharest), currency: .ron)

        #expect(text.headline.hasPrefix("≈"))
        #expect(text.headline.contains("/day until payday"))
        #expect(text.detail.contains("≈ 24 days left"))
        #expect(text.detail.contains("free this month"))
        #expect(text.accessibilityLabel.hasPrefix("About"), "VoiceOver hears a word, not the ≈ sign")
    }

    @Test func `Without a payday the card asks for one`() {
        let allowance = makeDashboard(payday: nil).spendingAllowance(now: .testNow, calendar: .bucharest)

        let text = SafeToSpendText(allowance: allowance, currency: .ron)

        #expect(allowance.timing == .noPayday)
        #expect(text.detail.contains("Set your payday"))
    }

    @Test func `Leftover money sent to savings is explained instead of a zero per day`() throws {
        let dashboard = makeDashboard(destination: .primarySavings)
        dashboard.monthlyHistory = MonthlyHistory([try november(destination: .primarySavings)])

        let text = SafeToSpendText(allowance: dashboard.spendingAllowance(now: .testNow, calendar: .bucharest), currency: .ron)

        #expect(text.headline == "Your leftover money goes to savings")
        #expect(text.detail.contains("days left"))
    }

    @Test func `Without a payday and nothing to spend, the card explains why instead of "≈ 0"`() {
        let allowance = makeDashboard(destination: .primarySavings, payday: nil)
            .spendingAllowance(now: .testNow, calendar: .bucharest)

        let text = SafeToSpendText(allowance: allowance, currency: .ron)

        #expect(text.headline == "Your leftover money goes to savings")
        #expect(text.detail.contains("Set your payday"))
    }

    /// 10000 income − 2000 rent − 25% of 8000 to savings.
    private let liveRemainingMoney: Decimal = 6000
}
