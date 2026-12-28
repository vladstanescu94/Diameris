import Foundation
import Testing
@testable import Domain

struct FinancialStandingTests {
    private let primary = AccountEntry(name: "ING", accountType: .primary, isPrimary: true, currentBalance: 1000)
    private let emergency = AccountEntry(name: "Rainy Day", accountType: .emergency, emergencyMultiplier: 3, currentBalance: 12000)
    private let savings = AccountEntry(name: "Vault", accountType: .savings, isPrimarySavings: true, currentBalance: 9000)
    private let personal = AccountEntry(name: "Fun", accountType: .personal, currentBalance: 5000)

    private func standing(
        accounts: [AccountEntry],
        expenses: [ExpenseEntry],
        income: Decimal = 10000
    ) -> FinancialStanding {
        FinancialStanding(
            income: income,
            expenses: expenses,
            allocation: Fixture.prioritized(),
            accounts: accounts,
            remainingDestination: .primary
        )
    }

    @Test func `Runway is emergency plus savings balances over monthly expenses`() throws {
        let result = standing(
            accounts: [primary, emergency, savings, personal],
            expenses: [Fixture.expense("Rent", 4000), Fixture.expense("Insurance", 12000, .annual)]
        )

        #expect(result.cushion == 21000, "Primary and personal money aren't set aside")
        #expect(result.monthlyExpenses == 5000, "The annual bill counts as 1000 a month")
        let runway = try #require(result.runwayMonths)
        #expect(abs(runway - 4.2) < 0.0001)
    }

    @Test func `Disabled expenses don't shorten the runway`() {
        let result = standing(
            accounts: [savings],
            expenses: [Fixture.expense("Rent", 3000), Fixture.expense("Gym", 1500, enabled: false)]
        )

        #expect(result.runwayMonths == 3)
    }

    @Test func `Without expenses there is no runway to measure`() {
        #expect(standing(accounts: [savings], expenses: []).runwayMonths == nil)
    }

    @Test func `An overdrawn savings account counts as nothing set aside`() {
        var overdrawn = savings
        overdrawn.currentBalance = -500

        let result = standing(accounts: [emergency, overdrawn], expenses: [Fixture.expense("Rent", 3000)])

        #expect(result.cushion == 12000)
    }

    @Test func `The emergency outlook comes from today's plan`() {
        // 10000 − 4000 = 6000 available, 25% = 1500 a month; 30000 − 12000 = 18000 left → 12 months.
        let result = standing(accounts: [primary, emergency, savings], expenses: [Fixture.expense("Rent", 4000)])

        #expect(result.emergencyFund.monthsToTarget == 12)
        #expect(result.emergencyBalance == 12000)
        #expect(result.emergencyProgress == 0.4, "12000 of 30000")
    }

    @Test func `No emergency progress without a target`() {
        let noIncome = standing(accounts: [primary, emergency], expenses: [], income: 0)
        let noEmergency = standing(accounts: [primary, savings], expenses: [])

        #expect(noIncome.emergencyProgress == nil)
        #expect(noEmergency.emergencyProgress == nil)
    }
}
