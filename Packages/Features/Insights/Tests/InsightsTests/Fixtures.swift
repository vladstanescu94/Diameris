import Foundation
import Domain
import Utilities
@testable import Insights

enum Fixture {
    static let primary = AccountEntry(name: "ING", accountType: .primary, isPrimary: true, currentBalance: 1000)
    static let emergency = AccountEntry(name: "Rainy Day", accountType: .emergency, emergencyMultiplier: 3, currentBalance: 25000)
    static let savings = AccountEntry(name: "Vault", accountType: .savings, isPrimarySavings: true, currentBalance: 5000)

    static let rent = ExpenseEntry(name: "Rent", amount: 3000, icon: "house")
    static let food = ExpenseEntry(name: "Food", amount: 1000, icon: "cart")
    static let gym = ExpenseEntry(name: "Gym", amount: 200, icon: "dumbbell", isEnabled: false)
    static let insurance = ExpenseEntry(
        name: "Insurance", amount: 1200, frequency: .annual, icon: "car", dueMonth: 3
    )

    static func input(
        expenses: [ExpenseEntry] = [rent, food, gym, insurance],
        history: MonthlyHistory = MonthlyHistory()
    ) -> InsightsInput {
        InsightsInput(
            currency: .ron,
            monthlyIncome: 10000,
            accounts: [primary, emergency, savings],
            expenses: expenses,
            allocation: SavingsAllocationEntry(percentage: 0.25),
            remainingDestination: .primary,
            history: history
        )
    }

    static func record(month: Date, savings: Decimal) -> MonthlyPlanRecord {
        MonthlyPlanRecord(
            month: month, income: 10000, totalExpenses: 4100, totalSavings: savings,
            remainingMoney: 5900 - savings, remainingDestination: .primary,
            transfersExecuted: true, plannedAt: month, accounts: []
        )
    }
}

extension Calendar {
    static var bucharest: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Bucharest")!
        return calendar
    }
}

/// Local midnight in Bucharest for a "yyyy-MM-dd" day.
func date(_ day: String) -> Date {
    let parts = day.split(separator: "-").compactMap { Int($0) }
    return Calendar.bucharest.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))!
}
