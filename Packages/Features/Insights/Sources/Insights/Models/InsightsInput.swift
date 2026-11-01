import Foundation
import Domain
import Utilities

/// Everything Insights reads, as plain values. The app target maps its stored models into this.
public struct InsightsInput: Sendable {
    public var currency: Currency
    public var monthlyIncome: Decimal
    public var accounts: [AccountEntry]
    /// All expenses, including switched-off ones (Domain skips those).
    public var expenses: [ExpenseEntry]
    public var allocation: SavingsAllocationEntry
    public var remainingDestination: RemainingMoneyDestination
    public var history: MonthlyHistory

    public init(
        currency: Currency,
        monthlyIncome: Decimal,
        accounts: [AccountEntry],
        expenses: [ExpenseEntry],
        allocation: SavingsAllocationEntry,
        remainingDestination: RemainingMoneyDestination,
        history: MonthlyHistory
    ) {
        self.currency = currency
        self.monthlyIncome = monthlyIncome
        self.accounts = accounts
        self.expenses = expenses
        self.allocation = allocation
        self.remainingDestination = remainingDestination
        self.history = history
    }
}
