import Foundation
import Testing
import Domain
@testable import Insights

@MainActor
struct WhatIfModelTests {
    private func loadedModel(expenses: [ExpenseEntry]? = nil) -> WhatIfModel {
        let model = WhatIfModel()
        model.load(
            expenses.map { Fixture.input(expenses: $0) } ?? Fixture.input(),
            nextContributionMonth: date("2026-11-01")
        )
        return model
    }

    @Test func `A fresh sandbox shows today's plan on both sides`() throws {
        let model = loadedModel()

        let before = try #require(model.before)
        #expect(model.after == before)
        #expect(before.monthlySavings == 1475)
        #expect(before.remainingMoney == 4425)
        #expect(model.scenario.isUnchanged)
    }

    @Test func `Only enabled expenses can be switched off, largest first`() {
        let model = loadedModel()

        #expect(model.expenseOptions.map(\.name) == ["Rent", "Food", "Insurance"])
        #expect(model.expenseOptions.last?.monthlyAmount == 100)
    }

    @Test func `Switching an expense off recomputes the plan and reset brings it back`() throws {
        let model = loadedModel()

        model.setIncluded(false, expenseId: Fixture.rent.id)

        #expect(model.isIncluded(Fixture.rent.id) == false)
        #expect(model.after?.totalExpenses == 1100)
        #expect(model.after?.monthlySavings == 2225, "25% of the 8900 left")
        #expect(model.before?.totalExpenses == 4100, "Before stays today's plan")

        model.reset()

        #expect(model.isIncluded(Fixture.rent.id))
        #expect(model.after == model.before)
    }

    @Test func `Overriding the savings rate starts from the current rate`() {
        let model = loadedModel()

        model.isSavingsRateOverridden = true

        #expect(model.scenario.savingsRate == 0.25)
        #expect(model.after == model.before)

        model.savingsRate = 0.5

        #expect(model.after?.monthlySavings == 2950)

        model.isSavingsRateOverridden = false

        #expect(model.scenario.savingsRate == nil)
    }

    @Test func `A salary change shows the resulting income`() {
        let model = loadedModel()

        model.scenario.salaryChange = 0.1

        #expect(model.scenarioIncome == 11000)
    }

    @Test func `Reloading keeps the experiment but forgets expenses that are gone`() {
        let model = loadedModel()
        model.scenario.salaryChange = 0.1
        model.setIncluded(false, expenseId: Fixture.rent.id)
        model.setIncluded(false, expenseId: Fixture.food.id)

        model.load(Fixture.input(expenses: [Fixture.food]), nextContributionMonth: date("2026-11-01"))

        #expect(model.scenario.salaryChange == 0.1)
        #expect(model.scenario.excludedExpenseIds == [Fixture.food.id])
        #expect(model.after?.totalExpenses == 0)
    }
}
