import SwiftUI
import DesignSystem
import SharedUI
import Utilities
import Domain

struct SalaryEntryStep: View {
    @Binding var income: Decimal
    let suggestion: NewMonthStart.IncomeSuggestion?
    /// This month's saved plan, when the run will replace it.
    let existingPlan: MonthlyPlanRecord?
    let currency: Currency
    let canContinue: Bool
    let onUseSuggestion: () -> Void
    let onContinue: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: Spacing.lg) {
                if let existingPlan {
                    RerunNotice(month: existingPlan.midMonth, plannedAt: existingPlan.plannedAt)
                }

                SalaryHeader()

                CurrencyAmountField(
                    amount: $income,
                    currency: .constant(currency),
                    showCurrencyPicker: false,
                    accessibilityLabel: "Salary received".localized,
                    focusOnAppear: true
                )

                if let suggestion {
                    IncomeSuggestionButton(
                        suggestion: suggestion,
                        currency: currency,
                        isApplied: income == suggestion.amount,
                        action: onUseSuggestion
                    )
                }
            }
            .padding(.horizontal, Spacing.lg)
            .padding(.vertical, Spacing.md)
        }
        .scrollDismissesKeyboard(.interactively)
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) {
            Button(action: onContinue) {
                Text("Continue".localized)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Spacing.sm)
            }
            .buttonStyle(.glassProminent)
            .tint(DiamerisColors.accentPrimaryFill)
            .disabled(!canContinue)
            .padding(.horizontal, Spacing.lg)
            .padding(.vertical, Spacing.sm)
        }
    }
}

// MARK: - Header

private struct SalaryHeader: View {
    var body: some View {
        VStack(spacing: Spacing.sm) {
            Image(systemName: "banknote.fill")
                .iconXl()
                .foregroundStyle(DiamerisColors.accentPrimary)
                .accessibilityHidden(true)

            Text("How much did you receive?".localized)
                .font(.title2)
                .fontWeight(.semibold)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
        }
    }
}

// MARK: - Re-run Notice

/// Shown when this month already has a saved plan, so a second run is a deliberate replacement.
struct RerunNotice: View {
    let month: Date
    let plannedAt: Date

    var body: some View {
        Label {
            Text(message)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "calendar.badge.checkmark")
                .foregroundStyle(DiamerisColors.accentSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.md)
        .background(DiamerisColors.accentSecondary.opacity(Opacity.faint), in: .rect(cornerRadius: CornerRadius.medium))
        .accessibilityElement(children: .combine)
    }

    private var message: String {
        let monthName = month.formatted(.dateTime.month(.wide))
        // The full month name: an abbreviation can end in a period ("1 nov."), doubling the
        // sentence's own.
        let day = plannedAt.formatted(.dateTime.day().month(.wide))
        return String(
            localized: "You already planned \(monthName) on \(day). Running it again replaces that plan.",
            bundle: .module,
            comment: "New Month re-run notice; first argument is a month name, second a date like November 1"
        )
    }
}

// MARK: - Suggestion

private struct IncomeSuggestionButton: View {
    let suggestion: NewMonthStart.IncomeSuggestion
    let currency: Currency
    let isApplied: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: isApplied ? "checkmark" : "arrow.uturn.backward")
                .font(.subheadline)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.glass)
        .disabled(isApplied)
    }

    private var title: String {
        let amount = AmountFormatter.formatForDisplay(suggestion.amount, currency: currency.rawValue)
        switch suggestion {
        case .lastMonth:
            return String(localized: "Same as last month · \(amount)", bundle: .module, comment: "Fills the salary with last month's amount")
        case .existingPlan:
            return String(localized: "Same as this month's plan · \(amount)", bundle: .module, comment: "Fills the salary with the amount of the plan being replaced")
        }
    }
}

#Preview {
    SalaryEntryStep(
        income: .constant(0),
        suggestion: .lastMonth(14303),
        existingPlan: nil,
        currency: .ron,
        canContinue: false,
        onUseSuggestion: {},
        onContinue: {}
    )
}
