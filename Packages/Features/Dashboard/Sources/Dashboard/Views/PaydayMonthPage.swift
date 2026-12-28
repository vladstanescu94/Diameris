import SwiftUI
import DesignSystem
import SharedUI
import Domain
import Utilities

/// New Month in the payday design: the salary, the savings balances and the transfers on one page.
/// Joint and Personal balances aren't asked for: they are meant to be spent.
struct PaydayMonthPage: View {
    @Bindable var flow: NewMonthFlowModel
    let currency: Currency
    let isSaving: Bool
    let onToggleTransfer: (UUID) -> Void
    let onConfirm: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: Spacing.md) {
                if let existingPlan = flow.start.existingPlan {
                    RerunNotice(month: existingPlan.midMonth, plannedAt: existingPlan.plannedAt)
                }

                SalaryCard(salary: $flow.income, suggestion: flow.incomeSuggestion, currency: currency)

                if !flow.savingsAccounts.isEmpty {
                    SavingsBalancesCard(flow: flow, currency: currency)
                }

                if flow.income > 0 {
                    PaydayTransfers(flow: flow, currency: currency, onToggleTransfer: onToggleTransfer)
                }
            }
            .padding(.horizontal, Spacing.lg)
            .padding(.vertical, Spacing.md)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            Button(action: onConfirm) {
                Label("I've made the transfers".localized, systemImage: "checkmark")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Spacing.sm)
            }
            .buttonStyle(.glassProminent)
            .tint(DiamerisColors.accentPrimaryFill)
            .disabled(isSaving || flow.income <= 0)
            .padding(.horizontal, Spacing.lg)
            .padding(.vertical, Spacing.sm)
        }
    }
}

private struct SavingsBalancesCard: View {
    @Bindable var flow: NewMonthFlowModel
    let currency: Currency

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(flow.start.isRerun
                     ? "Your savings before the transfers".localized
                     : "Your savings right now".localized)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)

                Text(flow.start.isRerun
                     ? "Change any that were wrong.".localized
                     : "Change these if you took money out.".localized)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            ForEach(flow.savingsAccounts) { account in
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Label {
                        Text(account.name)
                            .font(.subheadline)
                    } icon: {
                        Image(systemName: account.accountType.icon)
                            .foregroundStyle(account.accountType.color)
                    }
                    .accessibilityHidden(true)

                    CurrencyAmountField(
                        amount: $flow[balanceFor: account.id],
                        currency: .constant(currency),
                        showCurrencyPicker: false,
                        accessibilityLabel: account.name
                    )
                }
            }
        }
        .glassCard()
    }
}

private struct PaydayTransfers: View {
    @Bindable var flow: NewMonthFlowModel
    let currency: Currency
    let onToggleTransfer: (UUID) -> Void

    var body: some View {
        let plan = flow.plan
        let checklist = flow.checklist

        if plan.shortfall > 0 {
            ShortfallWarning(shortfall: plan.shortfall, currency: currency)
        }

        if flow.offersSavingsBoost {
            SavingsBoostToggle(isOn: $flow.savingsBoostEnabled, allocation: flow.savingsAllocation)
        }

        TransferChecklistCard(
            items: checklist.items,
            fullEmergencyFund: checklist.fullEmergencyFundName != nil,
            completedTransfers: flow.completedTransfers(in: checklist),
            sentAmounts: flow.sentAmounts,
            currency: currency,
            onToggle: onToggleTransfer
        )

        PrimaryAccountRow(primary: checklist.primary, currency: currency)
    }
}
