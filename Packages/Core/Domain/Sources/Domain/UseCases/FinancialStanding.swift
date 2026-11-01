import Foundation

/// "Where you stand": how long savings would last, and when the emergency fund fills up.
public struct FinancialStanding: Equatable, Sendable {
    /// Money set aside: emergency plus savings-type account balances (negative balances count as 0).
    public let cushion: Decimal
    /// Monthly equivalent of the enabled expenses.
    public let monthlyExpenses: Decimal
    /// `cushion ÷ monthlyExpenses`; nil when there are no expenses to cover.
    public let runwayMonths: Double?
    public let emergencyFund: EmergencyFundOutlook
    public let emergencyBalance: Decimal?

    public init(
        income: Decimal,
        expenses: [ExpenseEntry],
        allocation: SavingsAllocationEntry,
        accounts: [AccountEntry],
        remainingDestination: RemainingMoneyDestination
    ) {
        let plan = TransferCalculator.calculate(
            income: income,
            expenses: expenses,
            allocation: allocation,
            accounts: accounts,
            remainingDestination: remainingDestination
        )
        cushion = accounts
            .filter { Self.cushionTypes.contains($0.accountType) }
            .reduce(0) { $0 + max(0, $1.currentBalance) }
        monthlyExpenses = expenses.totalMonthly
        runwayMonths = monthlyExpenses > 0
            ? NSDecimalNumber(decimal: cushion / monthlyExpenses).doubleValue
            : nil
        emergencyFund = EmergencyFundOutlook(plan: plan, accounts: accounts)
        emergencyBalance = accounts.emergencyAccount?.currentBalance
    }

    static let cushionTypes: Set<AccountType> = [.emergency, .savings]
}
