import Foundation
import Testing
@testable import Dashboard
import Domain

/// The estimate itself is tested in Domain (`SpendingAllowanceTests`); these check that the
/// Dashboard feeds it this month's plan and the payday, and words the result as an estimate.
@MainActor
struct SpendingAllowanceCardTests {

    private func makeDashboard(destination: RemainingMoneyDestination = .personal, payday: Int? = 20) -> DashboardViewModel {
        let vm = DashboardViewModel()
        vm.monthlyIncome = 10000
        vm.savingsPercentage = 0.25
        vm.remainingMoneyDestination = destination
        vm.paydayDay = payday
        vm.accounts = [
            .fixture(name: "Primary", type: .primary, isPrimary: true),
            .fixture(name: "Savings", type: .savings, isPrimarySavings: true),
            .fixture(name: "Personal", type: .personal)
        ]
        vm.expenses = [.fixture(name: "Rent", amount: 2000)]
        return vm
    }

    @Test func `Without a plan this month the live plan's remaining money is spendable`() {
        let dashboard = makeDashboard()

        let allowance = dashboard.spendingAllowance(now: .testNow, calendar: .bucharest)

        #expect(allowance.spendable == dashboard.transferPlan.remainingMoney)
        #expect(allowance.spendable == 6000, "10000 - 2000 rent - 2000 savings")
        #expect(allowance.untilPayday?.daysLeft == 6, "14th to 19th November")
        #expect(allowance.untilPayday?.perDay == 1000)
    }

    @Test func `This month's saved plan is used instead of the live plan`() throws {
        let dashboard = makeDashboard()
        dashboard.monthlyHistory = MonthlyHistory([MonthlyPlanRecord(
            month: try date("2026-11-01"), income: 10000, totalExpenses: 2000, totalSavings: 7400,
            remainingMoney: 600, remainingDestination: .personal, transfersExecuted: true,
            plannedAt: try date("2026-11-01"), accounts: []
        )])

        let allowance = dashboard.spendingAllowance(now: .testNow, calendar: .bucharest)

        #expect(allowance.spendable == 600)
        #expect(allowance.isFromRecordedPlan)
    }

    @Test func `The card says "about" and the per-day amount, with days left and the monthly total`() {
        let allowance = makeDashboard().spendingAllowance(now: .testNow, calendar: .bucharest)

        let text = SafeToSpendText(allowance: allowance, currency: .ron)

        #expect(text.headline.hasPrefix("≈"))
        #expect(text.headline.contains("/day until payday"))
        #expect(text.detail.contains("6 days left"))
        #expect(text.detail.contains("free this month"))
        #expect(text.accessibilityLabel.hasPrefix("About"), "VoiceOver hears a word, not the ≈ sign")
    }

    @Test func `Without a payday the card asks for one`() {
        let allowance = makeDashboard(payday: nil).spendingAllowance(now: .testNow, calendar: .bucharest)

        let text = SafeToSpendText(allowance: allowance, currency: .ron)

        #expect(allowance.untilPayday == nil)
        #expect(text.detail.contains("Set your payday"))
    }

    @Test func `Leftover money sent to savings is explained instead of a zero per day`() {
        let allowance = makeDashboard(destination: .primarySavings).spendingAllowance(now: .testNow, calendar: .bucharest)

        let text = SafeToSpendText(allowance: allowance, currency: .ron)

        #expect(allowance.spendable == 0)
        #expect(text.headline == "Your leftover money goes to savings")
    }

    @Test func `Without a payday and nothing to spend, the card explains why instead of "≈ 0"`() {
        let allowance = makeDashboard(destination: .primarySavings, payday: nil)
            .spendingAllowance(now: .testNow, calendar: .bucharest)

        let text = SafeToSpendText(allowance: allowance, currency: .ron)

        #expect(text.headline == "Your leftover money goes to savings")
        #expect(text.detail.contains("Set your payday"))
    }
}
