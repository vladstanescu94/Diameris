import SwiftUI
import DesignSystem
import Domain
import Utilities

struct SummaryCard: View {
    let income: Decimal
    let expenses: Decimal
    let savings: Decimal
    let remainingMoney: Decimal
    let remainingDestination: RemainingMoneyDestination
    let shortfall: Decimal
    let status: MonthSummary.Status
    let currency: Currency
    /// Set only while the month's transfers are pending.
    var onMarkTransfersDone: (() -> Void)?
    var expensesChanged = false

    /// The last row names where the leftover money goes, not always personal spending.
    static func remainingLabel(for destination: RemainingMoneyDestination) -> String {
        switch destination {
        case .personal: "Personal Spending".localized
        case .primarySavings: "Extra Savings".localized
        case .primary: "Stays in Primary".localized
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            Label {
                Text("Monthly Summary".localized)
                    .font(.headline)
            } icon: {
                Image(systemName: "chart.pie.fill")
                    .foregroundStyle(DiamerisColors.accentPrimary)
            }
            .accessibilityAddTraits(.isHeader)

            MonthPlanStatusLine(status: status)

            if let onMarkTransfersDone {
                Button("I've made the transfers".localized, systemImage: "checkmark", action: onMarkTransfersDone)
                    .font(.subheadline)
                    .buttonStyle(.glass)
            }

            if expensesChanged, case .planned(let month, _, _) = status {
                ExpensesChangedHint(month: month)
            }

            Divider()

            VStack(spacing: Spacing.sm) {
                SummaryRow(
                    label: "Income".localized,
                    amount: income,
                    style: .neutral,
                    currency: currency
                )
                SummaryRow(
                    label: "Expenses".localized,
                    amount: expenses,
                    style: .negative,
                    currency: currency
                )
                SummaryRow(
                    label: "Savings".localized,
                    amount: savings,
                    style: .positive,
                    currency: currency
                )
                Divider()
                SummaryRow(
                    label: Self.remainingLabel(for: remainingDestination),
                    amount: remainingMoney,
                    style: .neutral,
                    currency: currency,
                    isTotal: true
                )
            }

            if shortfall > 0 {
                ShortfallWarning(shortfall: shortfall, currency: currency)
            }
        }
        .glassCard()
    }
}

// MARK: - Plan Status

/// Whether the numbers below are the plan the user saved this month or a live estimate.
private struct MonthPlanStatusLine: View {
    let status: MonthSummary.Status

    var body: some View {
        Label {
            Text(text)
                .font(.footnote)
                .foregroundStyle(.secondary)
        } icon: {
            Image(systemName: icon)
                .foregroundStyle(iconStyle)
        }
        .accessibilityElement(children: .combine)
    }

    private var text: String {
        switch status {
        case let .planned(month, plannedAt, transfersExecuted):
            let monthName = month.formatted(.dateTime.month(.wide))
            if transfersExecuted {
                let day = plannedAt.formatted(.dateTime.day().month(.abbreviated))
                return String(localized: "\(monthName) planned · \(day)", bundle: .module, comment: "Dashboard status; month name and the short date it was planned")
            }
            return String(localized: "\(monthName) planned · transfers pending", bundle: .module, comment: "Dashboard status when the plan was saved without making every transfer")
        case .notPlanned:
            return "Not planned yet this month".localized
        }
    }

    private var icon: String {
        switch status {
        case .planned(_, _, true): "checkmark.circle.fill"
        case .planned: "clock"
        case .notPlanned: "calendar.badge.plus"
        }
    }

    private var iconStyle: AnyShapeStyle {
        switch status {
        case .planned(_, _, true): AnyShapeStyle(DiamerisColors.positive)
        case .planned, .notPlanned: AnyShapeStyle(.secondary)
        }
    }
}

// MARK: - Expenses Changed

/// The month's transfers were worked out from other expenses than today's.
struct ExpensesChangedHint: View {
    let month: Date

    var body: some View {
        Label {
            Text(String(
                localized: "Expenses changed since you planned \(month.formatted(.dateTime.month(.wide)))",
                bundle: .module,
                comment: "Dashboard hint; the argument is a month name"
            ))
        } icon: {
            Image(systemName: "exclamationmark.arrow.triangle.2.circlepath")
                .foregroundStyle(DiamerisColors.accentSecondary)
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Summary Row

private struct SummaryRow: View {
    let label: String
    let amount: Decimal
    let style: RowStyle
    let currency: Currency
    var isTotal: Bool = false

    enum RowStyle {
        case neutral
        case positive
        case negative

        var color: Color {
            switch self {
            case .neutral: .primary
            case .positive: DiamerisColors.positive
            case .negative: DiamerisColors.negative
            }
        }
    }

    var body: some View {
        HStack {
            Text(label)
                .font(isTotal ? .headline : .subheadline)
                .foregroundStyle(isTotal ? .primary : .secondary)

            Spacer()

            Text(formattedAmount)
                .font(isTotal ? .headline : .subheadline)
                .bold(isTotal)
                .foregroundStyle(style.color)
        }
        .accessibilityElement(children: .combine)
    }

    private var formattedAmount: String {
        let prefix = style == .negative && amount > 0 ? "-" : ""
        return prefix + AmountFormatter.formatForDisplay(amount, currency: currency.rawValue)
    }
}

#Preview {
    SummaryCard(
        income: 14303,
        expenses: 5555,
        savings: 2397,
        remainingMoney: 573,
        remainingDestination: .personal,
        shortfall: 0,
        status: .planned(month: .now, plannedAt: .now, transfersExecuted: true),
        currency: .ron
    )
    .padding()
}
