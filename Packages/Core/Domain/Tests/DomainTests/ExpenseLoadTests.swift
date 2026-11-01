import Foundation
import Testing
@testable import Domain

struct ExpenseLoadTests {

    @Test(arguments: [
        (Decimal(0), ExpenseLoad.Level.comfortable),
        (Decimal(string: "6999.99")!, .comfortable),
        (7000, .tight),
        (Decimal(string: "8499.99")!, .tight),
        (8500, .high),
        (10_000, .high),
        (Decimal(string: "10000.01")!, .over),
        (15_000, .over)
    ])
    func `Levels switch exactly at 70, 85 and above 100 percent of income`(
        expenses: Decimal,
        level: ExpenseLoad.Level
    ) {
        let load = ExpenseLoad(monthlyExpenses: expenses, monthlyIncome: 10_000)

        #expect(load.level == level)
        #expect(load.needsWarning == (level != .comfortable))
    }

    @Test func `Annual expenses count per month and disabled ones are left out`() {
        let expenses = [
            Fixture.expense("Rent", 5000),
            Fixture.expense("RCA", 12_000, .annual),
            Fixture.expense("Gym", 3000, enabled: false)
        ]

        let load = ExpenseLoad(expenses: expenses, monthlyIncome: 7000)

        #expect(load.monthlyExpenses == 6000)
        #expect(load.level == .high)
        #expect(load.monthlyLeftover == 1000)
    }

    @Test(arguments: [Decimal(0), -500])
    func `Without income there is nothing to compare against, so no warning`(income: Decimal) {
        let load = ExpenseLoad(monthlyExpenses: 3000, monthlyIncome: income)

        #expect(load.level == nil)
        #expect(load.needsWarning == false)
        #expect(load.shareOfIncome == nil)
    }

    @Test func `Spending more than the income reports a negative leftover`() throws {
        let load = ExpenseLoad(monthlyExpenses: Decimal(string: "11200.50")!, monthlyIncome: 10_000)

        #expect(load.level == .over)
        #expect(load.monthlyLeftover == Decimal(string: "-1200.5"))
        let share = try #require(load.shareOfIncome)
        #expect(abs(share - 1.12005) < 0.000_001)
    }

    @Test func `Leftover is whole cents even for a third of an annual amount`() {
        let load = ExpenseLoad(
            expenses: [Fixture.expense("Tax", 1000, .annual)],
            monthlyIncome: 100
        )

        #expect(load.monthlyLeftover == Decimal(string: "16.67"))
        #expect(load.monthlyLeftover.isWholeCents)
    }
}
