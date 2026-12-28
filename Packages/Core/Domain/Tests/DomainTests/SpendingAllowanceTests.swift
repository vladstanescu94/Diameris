import Foundation
import Testing
@testable import Domain

struct SpendingAllowanceTests {
    private let primary = AccountEntry(name: "ING", accountType: .primary, isPrimary: true)
    private let savings = AccountEntry(name: "Vault", accountType: .savings, isPrimarySavings: true)
    private let personal = AccountEntry(name: "Me", accountType: .personal)
    private let joint = AccountEntry(name: "Joint", accountType: .joint)

    private var allAccounts: [AccountEntry] { [primary, savings, personal, joint] }

    /// 30 November 2026, 15:30 in Bucharest: November is planned and December's payday (the 8th)
    /// is 8 days away, today included.
    private func now() throws -> Date {
        try at(15, 30, on: "2026-11-30")
    }

    /// 3 November 2026, before November's payday (Friday the 6th).
    private func beforePayday() throws -> Date {
        try at(15, 30, on: "2026-11-03")
    }

    private func at(_ hour: Int, _ minute: Int, on day: String) throws -> Date {
        try #require(Calendar.bucharest.date(bySettingHour: hour, minute: minute, second: 0, of: try date(day)))
    }

    private func estimate(
        remaining: Decimal,
        to destination: RemainingMoneyDestination,
        accounts: [AccountEntry]? = nil,
        payday: Int? = 5
    ) throws -> SpendingAllowance {
        SpendingAllowance.estimate(
            remainingMoney: remaining,
            destination: destination,
            accounts: accounts ?? allAccounts,
            monthPlannedAt: try date("2026-11-06"),
            paydayWorkingDay: payday,
            now: try now(),
            calendar: .bucharest
        )
    }

    private func record(
        month: String,
        remaining: Decimal,
        to destination: RemainingMoneyDestination? = .personal,
        plannedAt: String
    ) throws -> MonthlyPlanRecord {
        MonthlyPlanRecord(
            month: try date(month),
            income: 5_000, totalExpenses: 3_000, totalSavings: 800, remainingMoney: remaining,
            remainingDestination: destination, transfersExecuted: true, plannedAt: try date(plannedAt), accounts: []
        )
    }

    private var livePlan: TransferPlan {
        Fixture.plan(income: 5_000, allocation: Fixture.prioritized(0), accounts: allAccounts, destination: .personal)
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
            paydayWorkingDay: nil, now: try now(), calendar: .bucharest
        )
        #expect(allowance.spendable == 2_000, "Only the remaining money, not the 1000 sent to Joint")
    }

    // MARK: - Pay cycle (payday: 5th working day; November 2026's is Friday the 6th)

    @Test func `Per day is spendable divided by the days left until the estimated payday, today included`() throws {
        let until = try #require(try estimate(remaining: 1_024, to: .personal).untilPayday)
        #expect(try until.nextPayday == date("2026-12-08"), "1 December is a holiday")
        #expect(until.daysLeft == 8, "30 November to 7 December")
        #expect(until.perDay == 128)
        #expect(try until.cycleStart == date("2026-11-06"))
    }

    @Test func `Per day rounds down so it never overstates`() throws {
        let until = try #require(try estimate(remaining: 1_020, to: .personal).untilPayday)
        #expect(until.perDay == 127, "1020 / 8 = 127.5")
    }

    @Test func `Once the month is planned, the cycle runs from the plan to next month's payday`() throws {
        let allowance = SpendingAllowance.estimate(
            remainingMoney: 3_500, destination: .personal, accounts: allAccounts,
            monthPlannedAt: try date("2026-11-02"), paydayWorkingDay: 5, now: try beforePayday(), calendar: .bucharest
        )

        let until = try #require(allowance.untilPayday)
        #expect(try until.cycleStart == date("2026-11-02"))
        #expect(try until.nextPayday == date("2026-12-08"), "1 December is a holiday")
        #expect(until.daysLeft == 35)
        #expect(until.perDay == 100)
    }

    @Test func `After the estimated payday of an unplanned month there's no per-day figure`() throws {
        let tenth = try at(12, 0, on: "2026-11-10")
        let allowance = SpendingAllowance.estimate(
            remainingMoney: 1_020, destination: .personal, accounts: allAccounts,
            paydayWorkingDay: 5, now: tenth, calendar: .bucharest
        )

        #expect(try allowance.timing == .paydayMayHaveLanded(estimatedPayday: date("2026-11-06")))
        #expect(allowance.untilPayday == nil)
        #expect(allowance.spendable == 1_020)
    }

    @Test func `Without a payday there is no per-day estimate`() throws {
        let allowance = try estimate(remaining: 1_020, to: .personal, payday: nil)
        #expect(allowance.spendable == 1_020)
        #expect(allowance.timing == .noPayday)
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
            paydayWorkingDay: 5, now: try now(), calendar: .bucharest
        )

        #expect(allowance.spendable == 1_200)
        #expect(allowance.remainingDestination == .primary)
        #expect(allowance.isFromRecordedPlan)
        #expect(try allowance.untilPayday?.nextPayday == date("2026-12-08"), "Planned: next month's payday")
    }

    @Test func `After payday, last month's record is ignored in favour of the live plan`() throws {
        let lastMonth = try record(month: "2026-10-01", remaining: 1_200, plannedAt: "2026-10-10")

        let allowance = SpendingAllowance.estimate(
            history: MonthlyHistory([lastMonth]), livePlan: livePlan, accounts: allAccounts,
            paydayWorkingDay: 5, now: try now(), calendar: .bucharest
        )

        #expect(allowance.spendable == 5_000)
        #expect(allowance.isFromRecordedPlan == false)
        #expect(try allowance.timing == .paydayMayHaveLanded(estimatedPayday: date("2026-11-06")))
    }

    // MARK: - Before this month's payday

    @Test func `Before payday, last month's plan is spread until this month's payday`() throws {
        let lastMonth = try record(month: "2026-10-01", remaining: 1_200, to: .primary, plannedAt: "2026-10-07")

        let allowance = SpendingAllowance.estimate(
            history: MonthlyHistory([lastMonth]), livePlan: livePlan, accounts: allAccounts,
            paydayWorkingDay: 5, now: try beforePayday(), calendar: .bucharest
        )

        #expect(allowance.spendable == 1_200, "October's money, not November's 5000 that arrives on payday")
        #expect(allowance.remainingDestination == .primary)
        #expect(allowance.isFromRecordedPlan)
        let until = try #require(allowance.untilPayday)
        #expect(try until.cycleStart == date("2026-10-07"))
        #expect(try until.nextPayday == date("2026-11-06"))
        #expect(until.daysLeft == 3)
        #expect(until.perDay == 400)
    }

    @Test func `Before payday, last month's remaining money sent to savings is not spendable`() throws {
        let lastMonth = try record(month: "2026-10-01", remaining: 1_200, to: .primarySavings, plannedAt: "2026-10-07")

        let allowance = SpendingAllowance.estimate(
            history: MonthlyHistory([lastMonth]), livePlan: livePlan, accounts: allAccounts,
            paydayWorkingDay: 5, now: try beforePayday(), calendar: .bucharest
        )

        #expect(allowance.spendable == 0)
        #expect(allowance.remainingGoesToSavings)
        #expect(allowance.untilPayday?.perDay == 0)
    }

    @Test(arguments: [nil, "2026-09-01"])
    func `Before payday with no plan for last month the estimate waits for payday`(olderMonth: String?) throws {
        let records = try olderMonth.map { [try record(month: $0, remaining: 1_200, plannedAt: $0)] } ?? []

        let allowance = SpendingAllowance.estimate(
            history: MonthlyHistory(records), livePlan: livePlan, accounts: allAccounts,
            paydayWorkingDay: 5, now: try beforePayday(), calendar: .bucharest
        )

        #expect(try allowance.timing == .waitingForPayday(estimatedPayday: date("2026-11-06")))
        #expect(allowance.untilPayday == nil, "No per-day figure from money that hasn't arrived")
        #expect(allowance.isFromRecordedPlan == false)
    }

    @Test func `Before payday without a payday set, this month's live plan is shown`() throws {
        let lastMonth = try record(month: "2026-10-01", remaining: 1_200, plannedAt: "2026-10-07")

        let allowance = SpendingAllowance.estimate(
            history: MonthlyHistory([lastMonth]), livePlan: livePlan, accounts: allAccounts,
            paydayWorkingDay: nil, now: try beforePayday(), calendar: .bucharest
        )

        #expect(allowance.spendable == 5_000)
        #expect(allowance.timing == .noPayday)
    }

    @Test func `Before the estimated payday, a month planned early uses its own plan up to next month's payday`() throws {
        let november = try record(month: "2026-11-01", remaining: 3_500, plannedAt: "2026-11-02")

        let allowance = SpendingAllowance.estimate(
            history: MonthlyHistory([november]), livePlan: livePlan, accounts: allAccounts,
            paydayWorkingDay: 5, now: try beforePayday(), calendar: .bucharest
        )

        #expect(allowance.spendable == 3_500)
        #expect(try allowance.untilPayday?.nextPayday == date("2026-12-08"))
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
            paydayWorkingDay: 5, now: try now(), calendar: .bucharest
        )

        #expect(allowance.spendable == 0)
        #expect(allowance.remainingGoesToSavings)
    }
}
