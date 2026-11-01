import Foundation
import Testing
@testable import Domain

struct EmergencyFundOutlookTests {
    private let primary = AccountEntry(name: "ING", accountType: .primary, isPrimary: true)
    private let savings = AccountEntry(name: "Vault", accountType: .savings, isPrimarySavings: true)
    private let rent = Fixture.expense("Rent", 2000)

    private func emergency(balance: Decimal, multiplier: Double? = 3) -> AccountEntry {
        AccountEntry(name: "Rainy Day", accountType: .emergency, emergencyMultiplier: multiplier, currentBalance: balance)
    }

    private func outlook(
        _ emergency: AccountEntry?,
        allocation: SavingsAllocationEntry = Fixture.prioritized(),
        income: Decimal = 10000
    ) -> EmergencyFundOutlook {
        let accounts = [primary, savings] + [emergency].compactMap { $0 }
        let plan = Fixture.plan(income: income, expenses: [rent], allocation: allocation, accounts: accounts)
        return EmergencyFundOutlook(plan: plan, accounts: accounts)
    }

    @Test func `Without an emergency account there is nothing to fill`() {
        #expect(outlook(nil) == .noEmergencyAccount)
    }

    @Test func `An emergency account without a multiplier has no target`() {
        #expect(outlook(emergency(balance: 0, multiplier: nil)) == .noTarget)
    }

    @Test func `No income means no target to size from`() {
        #expect(outlook(emergency(balance: 0), income: 0) == .noTarget)
    }

    @Test func `A fund at or above its target is funded`() {
        #expect(outlook(emergency(balance: 30000)) == .funded(target: 30000))
        #expect(outlook(emergency(balance: 31000)) == .funded(target: 30000))
    }

    @Test(arguments: [
        (balance: Decimal(25000), months: 3, contribution: Decimal(2000)),  // 5000 left at 2000 a month
        (balance: Decimal(26000), months: 2, contribution: Decimal(2000)),  // 4000 left, exactly two
        (balance: Decimal(29000), months: 1, contribution: Decimal(1000)),  // the last month only tops up
    ])
    func `Months to target round up the remaining over the monthly contribution`(
        balance: Decimal, months: Int, contribution: Decimal
    ) {
        // 10000 income − 2000 rent = 8000 available; 25% = 2000 a month to emergency first.
        let result = outlook(emergency(balance: balance))

        #expect(result == .onTrack(months: months, monthlyContribution: contribution, remaining: 30000 - balance, target: 30000))
        #expect(result.monthsToTarget == months)
    }

    @Test func `Split mode uses the emergency share as the contribution`() {
        let result = outlook(emergency(balance: 25000), allocation: Fixture.split(emergency: 700, savings: 500))

        #expect(result.monthsToTarget == 8, "5000 ÷ 700 = 7.1, so 8 months")
    }

    @Test func `A plan that sends the fund nothing never fills it`() {
        let result = outlook(emergency(balance: 25000), allocation: Fixture.split(emergency: 0, savings: 500))

        #expect(result == .notFunded(remaining: 5000, target: 30000))
        #expect(result.monthsToTarget == nil)
    }

    @Test func `The completion month counts the first contribution month as month one`() throws {
        let result = outlook(emergency(balance: 25000))
        let november = try date("2026-11-01")

        #expect(result.completionMonth(startingIn: .testNow, calendar: .bucharest) == (try date("2027-01-01")))
        #expect(outlook(emergency(balance: 30000)).completionMonth(startingIn: november, calendar: .bucharest) == nil)
    }

    // MARK: - Next Unplanned Month

    @Test func `Contributions start this month until it is planned, then next month`() throws {
        let november = MonthlyPlanRecord(
            month: try date("2026-11-01"), income: 10000, totalExpenses: 0, totalSavings: 0,
            remainingMoney: 10000, remainingDestination: .primary, transfersExecuted: true,
            plannedAt: .testNow, accounts: []
        )

        #expect(MonthlyHistory().nextUnplannedMonth(after: .testNow, calendar: .bucharest) == (try date("2026-11-01")))
        #expect(MonthlyHistory([november]).nextUnplannedMonth(after: .testNow, calendar: .bucharest) == (try date("2026-12-01")))
    }
}
