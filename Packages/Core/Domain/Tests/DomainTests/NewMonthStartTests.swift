import Foundation
import Testing
@testable import Domain

struct NewMonthStartTests {
    private let primary = AccountEntry(name: "ING", accountType: .primary, isPrimary: true, currentBalance: 2000)
    private let emergency = AccountEntry(name: "Rainy Day", accountType: .emergency, emergencyMultiplier: 3, currentBalance: 20000)
    private let savings = AccountEntry(name: "Vault", accountType: .savings, isPrimarySavings: true, currentBalance: 5000)

    private var accounts: [AccountEntry] { [primary, emergency, savings] }

    /// November's first run: the plan behind the balances now on record.
    private func novemberPlan() throws -> MonthlyPlanRecord {
        let before = accounts.map { account in
            var account = account
            account.currentBalance = account.isPrimary ? 1000 : account.currentBalance - 1500
            return account
        }
        let plan = Fixture.plan(income: 10000, accounts: before, destination: .primarySavings)
        return MonthlyPlanRecord.planned(
            month: try date("2026-11-01"),
            plan: plan,
            accounts: before,
            reconciledBalances: [:],
            transfersExecuted: true,
            plannedAt: try date("2026-11-01")
        )
    }

    @Test func `A first run starts from the balances on record and suggests the income on record`() {
        let start = NewMonthStart(
            accounts: accounts,
            incomeOnRecord: 8500,
            history: MonthlyHistory(),
            now: .testNow,
            calendar: .bucharest
        )

        #expect(start.isRerun == false)
        #expect(start.balances == [primary.id: 2000, emergency.id: 20000, savings.id: 5000])
        #expect(start.incomeSuggestion == .lastMonth(8500))
    }

    @Test func `A re-run starts from the balances before this month's transfers, so they aren't added twice`() throws {
        let november = try novemberPlan()
        let start = NewMonthStart(
            accounts: accounts,
            incomeOnRecord: 10000,
            history: MonthlyHistory([november]),
            now: .testNow,
            calendar: .bucharest
        )

        #expect(start.isRerun)
        #expect(start.existingPlan == november)
        #expect(start.balances == [primary.id: 1000, emergency.id: 18500, savings.id: 3500])
        #expect(start.incomeSuggestion == .existingPlan(10000))
    }

    @Test func `An account added after this month's plan starts from its balance on record`() throws {
        let personal = AccountEntry(name: "Pocket", accountType: .personal, currentBalance: 300)
        let start = NewMonthStart(
            accounts: accounts + [personal],
            incomeOnRecord: 10000,
            history: MonthlyHistory([try novemberPlan()]),
            now: .testNow,
            calendar: .bucharest
        )

        #expect(start.balances[personal.id] == 300)
    }

    @Test func `Last month's plan is suggested over the income on record`() throws {
        let october = MonthlyPlanRecord(
            month: try date("2026-10-01"),
            income: 9200,
            totalExpenses: 0,
            totalSavings: 0,
            remainingMoney: 9200,
            remainingDestination: .primary,
            transfersExecuted: true,
            plannedAt: try date("2026-10-01"),
            accounts: []
        )
        let start = NewMonthStart(
            accounts: accounts,
            incomeOnRecord: 9500,
            history: MonthlyHistory([october]),
            now: .testNow,
            calendar: .bucharest
        )

        #expect(start.isRerun == false)
        #expect(start.month == (try date("2026-11-01")))
        #expect(start.incomeSuggestion == .lastMonth(9200))
    }

    @Test func `No income on record and no history means no suggestion`() {
        let start = NewMonthStart(accounts: accounts, incomeOnRecord: 0, history: MonthlyHistory(), now: .testNow, calendar: .bucharest)

        #expect(start.incomeSuggestion == nil)
    }
}
