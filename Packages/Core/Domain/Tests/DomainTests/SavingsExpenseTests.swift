import Foundation
import Testing
@testable import Domain

/// An expense paid into a savings or emergency account is money saved, not spent.
struct SavingsExpenseTests {
    private let primary = AccountEntry(name: "ING", accountType: .primary, isPrimary: true)
    private let savings = AccountEntry(name: "Savings", accountType: .savings, isPrimarySavings: true)
    private let joint = AccountEntry(name: "Joint", accountType: .joint)
    private let personal = AccountEntry(name: "Personal", accountType: .personal)

    private var accounts: [AccountEntry] { [primary, savings, joint, personal] }

    /// 16,000 income: 4,000 bills in primary, 4,000 food in Joint, 5,000 put aside in Savings;
    /// a quarter of the 3,000 left is saved.
    private func plan(destination: RemainingMoneyDestination = .personal, income: Decimal = 16_000) -> TransferPlan {
        Fixture.plan(
            income: income,
            expenses: [
                Fixture.expense("Rent", 4000),
                Fixture.expense("Food", 4000, linkedTo: joint),
                Fixture.expense("Avans", 5000, linkedTo: savings)
            ],
            accounts: accounts,
            destination: destination
        )
    }

    private func record(_ plan: TransferPlan) throws -> MonthlyPlanRecord {
        MonthlyPlanRecord.planned(
            month: try date("2026-12-01"), plan: plan, accounts: accounts,
            reconciledBalances: [:], transfersExecuted: true, plannedAt: try date("2026-12-04")
        )
    }

    @Test func `Money put aside counts as saved while every transfer stays the same`() {
        let plan = plan()

        #expect(plan.saved == 5750)
        #expect(plan.bills == 8000)
        #expect(plan.income - plan.bills - plan.saved == plan.remainingMoney)
        #expect(plan.totalExpenses == 13_000, "The plan itself is unchanged")
        #expect(TransferChecklist(plan: plan, accounts: accounts).amount(to: savings.id) == 5750)
    }

    @Test(arguments: [RemainingMoneyDestination.personal, .primary, .primarySavings])
    func `A saved month gives the same figures as its plan, wherever the leftover goes`(destination: RemainingMoneyDestination) throws {
        let plan = plan(destination: destination)
        let record = try record(plan)

        #expect(record.saved == plan.saved)
        #expect(record.bills == plan.bills)
        #expect(MonthPlanFigures(record: record, liveDestination: .personal).totalSavings == 5750)
        #expect(MonthPlanFigures(livePlan: plan).totalExpenses == 8000)
    }

    @Test func `History counts it as saved`() throws {
        let trend = HistoryTrend(history: MonthlyHistory([try record(plan())]))

        #expect(trend.totalSaved == 5750)
        #expect(trend.points.map(\.expenses) == [8000])
    }

    @Test func `The expense warning leaves it out`() {
        let expenses = [
            Fixture.expense("Rent", 7800),
            Fixture.expense("Avans", 5000, linkedTo: savings)
        ]

        let load = ExpenseLoad(expenses: expenses, monthlyIncome: 16_000, savingsAccountIds: [savings.id])

        #expect(load.monthlyExpenses == 7800)
        #expect(load.level == .comfortable)
    }

    @Test func `A short month still reports the full shortfall`() throws {
        let plan = plan(income: 10_000)

        #expect(plan.shortfall == 3000)
        #expect(try record(plan).shortfall == 3000)
    }

    @Test func `What-if counts it as saved, but the savings rate stays the share of what's left`() {
        let baseline = WhatIfBaseline(
            income: 16_000,
            expenses: [Fixture.expense("Rent", 8000), Fixture.expense("Avans", 5000, linkedTo: savings)],
            allocation: Fixture.split(emergency: 0, savings: 750),
            accounts: accounts,
            remainingDestination: .personal
        )

        let outcome = baseline.outcome(for: WhatIfScenario())

        #expect(outcome.monthlySavings == 5750)
        #expect(outcome.totalExpenses == 8000)
        #expect(outcome.savedOverProjection == 69_000)
        #expect(baseline.currentSavingsRate == 0.25)
    }

    // MARK: - Redoing a month

    @Test func `Only transfers that were made count as already sent`() throws {
        var record = try record(plan())
        #expect(record.amountSent(to: joint.id) == 4000)
        #expect(record.amountSent(to: primary.id) == 0, "Money leaves primary")

        record.transfersExecuted = false
        #expect(record.amountSent(to: joint.id) == 0)
    }

    @Test func `A plan is out of date once its expenses changed`() throws {
        let record = try record(plan())
        #expect(record.expensesChanged(since: plan()) == false)
        #expect(record.expensesChanged(since: plan(income: 20_000)) == false, "The salary isn't an expense")

        let withGym = Fixture.plan(
            income: 16_000, expenses: [Fixture.expense("Everything", 13_200)], accounts: accounts
        )
        #expect(record.expensesChanged(since: withGym))
    }

    @Test func `A saved month lists the same transfers as its plan`() throws {
        let plan = plan()
        let fromPlan = TransferChecklist(plan: plan, accounts: accounts)
        let fromRecord = TransferChecklist(record: try record(plan))

        #expect(Set(fromRecord.items.map(\.id)) == Set(fromPlan.items.map(\.id)))
        for item in fromPlan.items {
            #expect(fromRecord.amount(to: item.id) == item.amount)
        }
        #expect(fromRecord.primary.accountName == "ING")
        #expect(fromRecord.primary.amount == fromPlan.primary.amount)
    }
}
