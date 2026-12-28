import Foundation

/// How much of the monthly income the planned expenses take, for the "expenses too close to
/// income" warning (03-Expenses.md › Expense Load Warning).
///
/// Expenses are the monthly equivalent of the **enabled** ones (an annual 1 200 counts as 100), the
/// without the ones paid into a savings or emergency account: that money is saved, not spent.
public struct ExpenseLoad: Equatable, Sendable {
    public enum Level: Comparable, Sendable {
        /// Below `tightThreshold`: no warning.
        case comfortable
        /// From `tightThreshold`: little room left for savings.
        case tight
        /// From `highThreshold` up to and including 100%.
        case high
        /// Above 100%: expenses cost more than the income.
        case over
    }

    // Written as integer fractions: a `0.70` literal goes through `Double` and isn't exactly 0.7,
    // which would move the boundary.

    /// Expenses at or above 70% of income leave little room for savings.
    public static let tightThreshold: Decimal = 70 / 100

    /// Expenses at or above 85% of income leave almost nothing for savings and spending.
    public static let highThreshold: Decimal = 85 / 100

    /// Expenses strictly above this share of income cost more than the user earns.
    public static let overThreshold: Decimal = 1

    public let monthlyExpenses: Decimal
    public let monthlyIncome: Decimal

    public init(monthlyExpenses: Decimal, monthlyIncome: Decimal) {
        self.monthlyExpenses = monthlyExpenses
        self.monthlyIncome = monthlyIncome
    }

    public init(expenses: some Sequence<ExpenseEntry>, monthlyIncome: Decimal, savingsAccountIds: Set<UUID> = []) {
        let bills = expenses.filter { expense in
            !(expense.linkedAccountId.map(savingsAccountIds.contains) ?? false)
        }
        self.init(monthlyExpenses: bills.totalMonthly, monthlyIncome: monthlyIncome)
    }

    /// Nil when there is no income to compare against (none recorded yet), so no warning is shown.
    public var level: Level? {
        guard monthlyIncome > 0 else { return nil }
        // Compared as products, not a quotient: `expenses / income` can be a repeating decimal
        // that lands a hair under a threshold it actually meets.
        if monthlyExpenses > monthlyIncome * Self.overThreshold { return .over }
        if monthlyExpenses >= monthlyIncome * Self.highThreshold { return .high }
        if monthlyExpenses >= monthlyIncome * Self.tightThreshold { return .tight }
        return .comfortable
    }

    /// Whether the Expenses tab should warn: tight, high or over.
    public var needsWarning: Bool {
        guard let level else { return false }
        return level >= .tight
    }

    /// Expenses as a fraction of income (0.87 = 87%), for display. Nil without income.
    public var shareOfIncome: Double? {
        guard monthlyIncome > 0 else { return nil }
        return NSDecimalNumber(decimal: monthlyExpenses / monthlyIncome).doubleValue
    }

    /// Income left each month after expenses, in whole cents; negative when expenses are higher.
    public var monthlyLeftover: Decimal {
        (monthlyIncome - monthlyExpenses).roundedToCents
    }
}
