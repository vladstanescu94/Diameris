import Foundation
import Testing
@testable import Domain

struct WhatIfTests {
    private let primary = AccountEntry(name: "ING", accountType: .primary, isPrimary: true)
    private let emergency = AccountEntry(name: "Rainy Day", accountType: .emergency, emergencyMultiplier: 3, currentBalance: 25000)
    private let savings = AccountEntry(name: "Vault", accountType: .savings, isPrimarySavings: true)
    private let rent = Fixture.expense("Rent", 3000)
    private let food = Fixture.expense("Food", 1000)

    private func baseline(
        allocation: SavingsAllocationEntry = Fixture.prioritized(),
        accounts: [AccountEntry]? = nil
    ) -> WhatIfBaseline {
        WhatIfBaseline(
            income: 10000,
            expenses: [rent, food],
            allocation: allocation,
            accounts: accounts ?? [primary, emergency, savings],
            remainingDestination: .primary
        )
    }

    @Test func `An unchanged scenario shows today's plan`() {
        let outcome = baseline().outcome(for: WhatIfScenario())

        #expect(WhatIfScenario().isUnchanged)
        #expect(outcome.income == 10000)
        #expect(outcome.totalExpenses == 4000)
        #expect(outcome.monthlySavings == 1500, "25% of the 6000 left after expenses")
        #expect(outcome.remainingMoney == 4500)
        #expect(outcome.shortfall == 0)
        #expect(outcome.emergencyFund.monthsToTarget == 4, "5000 left at 1500 a month")
    }

    @Test func `A raise grows income, savings and the emergency target`() {
        let outcome = baseline().outcome(for: WhatIfScenario(salaryChange: 0.1))

        #expect(outcome.income == 11000)
        #expect(outcome.monthlySavings == 1750)
        #expect(outcome.remainingMoney == 5250)
        #expect(outcome.emergencyFund.monthsToTarget == 5, "Target 33000: 8000 left at 1750 a month")
    }

    @Test func `Salary changes are limited to the allowed range`() {
        #expect(baseline().outcome(for: WhatIfScenario(salaryChange: -0.9)).income == 5000)
    }

    @Test func `An extra expense comes out of what's left before savings`() {
        let outcome = baseline().outcome(for: WhatIfScenario(extraMonthlyExpense: 500))

        #expect(outcome.totalExpenses == 4500)
        #expect(outcome.monthlySavings == 1375)
        #expect(outcome.remainingMoney == 4125)
    }

    @Test func `Switching off an expense frees its money`() {
        let outcome = baseline().outcome(for: WhatIfScenario(excludedExpenseIds: [food.id]))

        #expect(outcome.totalExpenses == 3000)
        #expect(outcome.monthlySavings == 1750)
    }

    @Test func `A savings rate replaces the settings and ignores boost`() {
        let boosted = baseline(allocation: Fixture.prioritized(0.25, boost: true))

        #expect(boosted.outcome(for: WhatIfScenario()).monthlySavings == 4500, "Boost: 75% of 6000")
        #expect(boosted.outcome(for: WhatIfScenario(savingsRate: 0.5)).monthlySavings == 3000)
    }

    @Test func `Saving nothing leaves the emergency fund unfunded`() {
        let outcome = baseline().outcome(for: WhatIfScenario(savingsRate: 0))

        #expect(outcome.monthlySavings == 0)
        #expect(outcome.savedOverProjection == 0)
        #expect(outcome.emergencyFund == .notFunded(remaining: 5000, target: 30000))
    }

    @Test func `Expenses above a lower salary show a shortfall and no savings`() {
        let outcome = baseline().outcome(for: WhatIfScenario(salaryChange: -0.5, extraMonthlyExpense: 2000))

        #expect(outcome.income == 5000)
        #expect(outcome.shortfall == 1000)
        #expect(outcome.monthlySavings == 0)
    }

    // MARK: - Projection

    @Test func `A year of savings keeps the same pool once the fund overflows into savings`() {
        #expect(baseline().outcome(for: WhatIfScenario()).savedOverProjection == 18000)
    }

    @Test func `Without a savings account the year stops saving once the fund is full`() {
        let outcome = baseline(accounts: [primary, emergency]).outcome(for: WhatIfScenario())

        #expect(outcome.savedOverProjection == 5000, "1500 × 3 then the last 500, then nothing to receive it")
    }

    @Test func `Projecting doesn't change the baseline accounts`() {
        let whatIf = baseline()
        _ = whatIf.outcome(for: WhatIfScenario(salaryChange: 0.2))

        #expect(whatIf.accounts.map(\.currentBalance) == [0, 25000, 0])
    }

    // MARK: - Current Savings Rate

    @Test func `The current rate is the effective percentage in percentage mode`() {
        #expect(baseline(allocation: Fixture.prioritized(0.25, boost: true)).currentSavingsRate == 0.75)
    }

    @Test func `Fixed amounts are expressed as a share of what's left`() {
        let rate = baseline(allocation: Fixture.split(emergency: 600, savings: 600)).currentSavingsRate

        #expect(abs(rate - 0.2) < 0.0001, "1200 of the 6000 left after expenses")
    }
}
