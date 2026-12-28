import SwiftUI
import Domain
import DesignSystem
import SharedUI
import Utilities

/// Warns when expenses take most of the income (03-Expenses.md › Expense Load Warning). Shows
/// nothing while the load is comfortable or no income is recorded.
struct ExpenseLoadBanner: View {
    let load: ExpenseLoad
    let currencyCode: String

    var body: some View {
        if let message = Self.message(for: load, currencyCode: currencyCode) {
            WarningBanner(message, severity: load.level == .over ? .critical : .caution)
        }
    }

    /// The warning text for `load`, or nil when there is nothing to warn about.
    static func message(for load: ExpenseLoad, currencyCode: String) -> String? {
        guard load.needsWarning, let level = load.level, let share = load.shareOfIncome else { return nil }
        let percent = share.formatted(.percent.precision(.fractionLength(0)))
        let amount = AmountFormatter.formatForDisplay(abs(load.monthlyLeftover), currency: currencyCode)

        switch level {
        case .comfortable:
            return nil
        case .tight:
            return String(
                localized: "Expenses use \(percent) of your income, leaving \(amount) a month for savings and spending.",
                bundle: .module,
                comment: "Expenses tab warning at 70–85% of income. First: percent of income; second: money left per month."
            )
        case .high:
            return String(
                localized: "Expenses use \(percent) of your income. Only \(amount) a month is left for savings and spending.",
                bundle: .module,
                comment: "Expenses tab warning at 85–100% of income. First: percent of income; second: money left per month."
            )
        case .over:
            return String(
                localized: "Expenses are \(percent) of your income, \(amount) a month more than you earn.",
                bundle: .module,
                comment: "Expenses tab warning above 100% of income. First: percent of income; second: monthly shortfall."
            )
        }
    }
}

#Preview {
    VStack(spacing: Spacing.md) {
        ExpenseLoadBanner(load: ExpenseLoad(monthlyExpenses: 7_400, monthlyIncome: 10_000), currencyCode: "RON")
        ExpenseLoadBanner(load: ExpenseLoad(monthlyExpenses: 8_700, monthlyIncome: 10_000), currencyCode: "RON")
        ExpenseLoadBanner(load: ExpenseLoad(monthlyExpenses: 11_200, monthlyIncome: 10_000), currencyCode: "RON")
    }
    .padding()
}
