import Foundation
import Testing
@testable import Domain

struct SpendingAllowanceTests {
    private let primary = AccountEntry(name: "ING", accountType: .primary, isPrimary: true)
    private let savings = AccountEntry(name: "Vault", accountType: .savings, isPrimarySavings: true)
    private let personal = AccountEntry(name: "Me", accountType: .personal)
    private let joint = AccountEntry(name: "Joint", accountType: .joint)

    private var allAccounts: [AccountEntry] { [primary, savings, personal, joint] }

    /// 3 November 2026, 15:30 in Bucharest.
    private func now() throws -> Date {
        try #require(Calendar.bucharest.date(bySettingHour: 15, minute: 30, second: 0, of: try date("2026-11-03")))
    }

    private func estimate(
        remaining: Decimal,
        to destination: RemainingMoneyDestination,
        accounts: [AccountEntry]? = nil,
        payday: Int? = 15
    ) throws -> SpendingAllowance {
        SpendingAllowance.estimate(
            remainingMoney: remaining,
            destination: destination,
            accounts: accounts ?? allAccounts,
            paydayDay: payday,
            now: try now(),
            calendar: .bucharest
        )
    }

    // MARK: - What counts as spendable

    @Test(arguments: [RemainingMoneyDestination.personal, .primary])
    func `Remaining money for spending or kept in primary is spendable`(destination: RemainingMoneyDestination) throws {
        #expect(try estimate(remaining: 1_020, to: destination).spendable == 1_020)
    }

    @Test func `Remaining money sent to savings is not spendable`() throws {
        let allowance = try estimate(remaining: 1_020, to: .primarySavings)
        #expect(allowance.spendable == 0)
        #expect(allowance.remainingGoesToSavings)
        #expect(allowance.untilPayday?.perDay == 0)
    }

    @Test func `Savings with no savings account stays in primary, so it is spendable`() throws {
        let allowance = try estimate(remaining: 500, to: .primarySavings, accounts: [primary, personal])
        #expect(allowance.spendable == 500)
        #expect(allowance.remainingDestination == .primary)
    }

    @Test(arguments: [Decimal(0), -250])
    func `No or negative remaining money means nothing to spend`(remaining: Decimal) throws {
        let allowance = try estimate(remaining: remaining, to: .personal)
        #expect(allowance.spendable == 0)
        #expect(allowance.untilPayday?.perDay == 0)
    }

    @Test func `Money moved for linked expenses is not spendable`() throws {
        let plan = Fixture.plan(
            income: 5_000,
            expenses: [Fixture.expense("Rent", 2_000), Fixture.expense("Groceries", 1_000, linkedTo: joint)],
            allocation: Fixture.prioritized(0),
            accounts: allAccounts,
            destination: .personal
        )
        let allowance = SpendingAllowance.estimate(
            history: MonthlyHistory(), livePlan: plan, accounts: allAccounts,
            paydayDay: nil, now: try now(), calendar: .bucharest
        )
        #expect(allowance.spendable == 2_000, "Only the remaining money, not the 1000 sent to Joint")
    }

    // MARK: - Per day until payday

    @Test func `Per day is spendable divided by the days left, today included`() throws {
        // 3rd → 15th November: 12 days (3rd to 14th).
        let until = try #require(try estimate(remaining: 1_020, to: .personal).untilPayday)
        #expect(until.daysLeft == 12)
        #expect(until.perDay == 85)
        #expect(try until.nextPayday == date("2026-11-15"))
    }

    @Test func `Per day rounds down so it never overstates`() throws {
        let until = try #require(try estimate(remaining: 1_000, to: .personal).untilPayday)
        #expect(until.perDay == 83, "1000 / 12 = 83.33")
    }

    @Test func `On payday the money is spread over the whole month`() throws {
        let until = try #require(try estimate(remaining: 3_000, to: .personal, payday: 3).untilPayday)
        #expect(until.daysLeft == 30)
        #expect(until.perDay == 100)
    }

    @Test func `Payday 31 in November is the 30th`() throws {
        let until = try #require(try estimate(remaining: 2_700, to: .personal, payday: 31).untilPayday)
        #expect(try until.nextPayday == date("2026-11-30"))
        #expect(until.daysLeft == 27)
        #expect(until.perDay == 100)
    }

    @Test func `Without a payday there is no per-day estimate`() throws {
        let allowance = try estimate(remaining: 1_020, to: .personal, payday: nil)
        #expect(allowance.spendable == 1_020)
        #expect(allowance.untilPayday == nil)
    }

    // MARK: - Recorded vs live plan

    @Test func `This month's recorded plan wins over the live plan`() throws {
        let livePlan = Fixture.plan(income: 5_000, allocation: Fixture.prioritized(0), accounts: allAccounts, destination: .personal)
        let record = MonthlyPlanRecord(
            month: MonthlyHistory.monthStart(of: try now(), calendar: .bucharest),
            income: 5_000, totalExpenses: 3_000, totalSavings: 800, remainingMoney: 1_200,
            remainingDestination: .primary, transfersExecuted: true, plannedAt: try now(), accounts: []
        )

        let allowance = SpendingAllowance.estimate(
            history: MonthlyHistory([record]), livePlan: livePlan, accounts: allAccounts,
            paydayDay: 15, now: try now(), calendar: .bucharest
        )

        #expect(allowance.spendable == 1_200)
        #expect(allowance.remainingDestination == .primary)
        #expect(allowance.isFromRecordedPlan)
    }

    @Test func `A record from last month is ignored in favour of the live plan`() throws {
        let livePlan = Fixture.plan(income: 5_000, allocation: Fixture.prioritized(0), accounts: allAccounts, destination: .personal)
        let lastMonth = MonthlyPlanRecord(
            month: try date("2026-10-01"),
            income: 5_000, totalExpenses: 3_000, totalSavings: 800, remainingMoney: 1_200,
            remainingDestination: .primary, transfersExecuted: true, plannedAt: try date("2026-10-10"), accounts: []
        )

        let allowance = SpendingAllowance.estimate(
            history: MonthlyHistory([lastMonth]), livePlan: livePlan, accounts: allAccounts,
            paydayDay: 15, now: try now(), calendar: .bucharest
        )

        #expect(allowance.spendable == 5_000)
        #expect(allowance.isFromRecordedPlan == false)
    }

    @Test func `A record saved before destinations were stored uses the live destination`() throws {
        let livePlan = Fixture.plan(income: 5_000, allocation: Fixture.prioritized(0), accounts: allAccounts, destination: .primarySavings)
        let record = MonthlyPlanRecord(
            month: MonthlyHistory.monthStart(of: try now(), calendar: .bucharest),
            income: 5_000, totalExpenses: 3_000, totalSavings: 800, remainingMoney: 1_200,
            remainingDestination: nil, transfersExecuted: true, plannedAt: try now(), accounts: []
        )

        let allowance = SpendingAllowance.estimate(
            history: MonthlyHistory([record]), livePlan: livePlan, accounts: allAccounts,
            paydayDay: 15, now: try now(), calendar: .bucharest
        )

        #expect(allowance.spendable == 0)
        #expect(allowance.remainingGoesToSavings)
    }
}
