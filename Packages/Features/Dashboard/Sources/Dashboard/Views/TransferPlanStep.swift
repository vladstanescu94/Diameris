import SwiftUI
import UIKit
import DesignSystem
import SharedUI
import Domain
import Utilities

struct TransferPlanStep: View {
    let transferPlan: TransferPlan
    let checklist: TransferChecklist
    let completedTransfers: Set<UUID>
    var savingsBoost: Binding<Bool>?
    var savingsAllocation = SavingsAllocationEntry()
    let currency: Currency
    var isSaving = false
    let onToggleTransfer: (UUID) -> Void
    let onConfirm: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: Spacing.md) {
                if transferPlan.shortfall > 0 {
                    verificationBadge
                }

                TransferPlanSummary(
                    income: transferPlan.income,
                    expenses: transferPlan.totalExpenses,
                    availableIncome: transferPlan.availableIncome,
                    currency: currency
                )

                if let savingsBoost {
                    SavingsBoostToggle(isOn: savingsBoost, allocation: savingsAllocation)
                }

                TransferChecklistCard(
                    items: checklist.items,
                    fullEmergencyFund: checklist.fullEmergencyFundName != nil,
                    completedTransfers: completedTransfers,
                    currency: currency,
                    onToggle: onToggleTransfer
                )

                PrimaryAccountRow(primary: checklist.primary, currency: currency)

                if transferPlan.shortfall == 0 {
                    verificationBadge
                }
            }
            .padding(.horizontal, Spacing.lg)
            .padding(.vertical, Spacing.md)
        }
        .scrollIndicators(.hidden)
        .safeAreaInset(edge: .bottom) {
            Button(action: onConfirm) {
                Label("I've made the transfers".localized, systemImage: "checkmark")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Spacing.sm)
            }
            .buttonStyle(.glassProminent)
            .tint(DiamerisColors.accentPrimaryFill)
            .disabled(isSaving)
            .padding(.horizontal, Spacing.lg)
            .padding(.vertical, Spacing.sm)
        }
    }

    /// Leads the plan when there is a shortfall so the warning is seen before the transfers.
    private var verificationBadge: some View {
        TransferPlanVerificationBadge(
            isBalanced: transferPlan.isBalanced,
            shortfall: transferPlan.shortfall,
            currency: currency
        )
    }
}

// MARK: - Transfer Plan Summary

private struct TransferPlanSummary: View {
    let income: Decimal
    let expenses: Decimal
    let availableIncome: Decimal
    let currency: Currency

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            Label {
                Text("Your Transfer Plan".localized)
                    .font(.headline)
            } icon: {
                Image(systemName: "list.clipboard.fill")
                    .foregroundStyle(DiamerisColors.accentPrimary)
            }
            .accessibilityAddTraits(.isHeader)

            HStack {
                Text("Income".localized)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(formatAmount(income))
            }
            .font(.subheadline)
            .accessibilityElement(children: .combine)

            HStack {
                Text("Expenses".localized)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(formatAmount(expenses, negative: true))
                    .foregroundStyle(DiamerisColors.negative)
            }
            .font(.subheadline)
            .accessibilityElement(children: .combine)

            Divider()

            HStack {
                Text("Available".localized)
                    .bold()
                Spacer()
                Text(formatAmount(availableIncome))
                    .bold()
            }
            .font(.subheadline)
            .accessibilityElement(children: .combine)
        }
        .glassCard()
    }

    private func formatAmount(_ amount: Decimal, negative: Bool = false) -> String {
        let prefix = negative && amount > 0 ? "-" : ""
        return prefix + AmountFormatter.formatForDisplay(amount, currency: currency.rawValue)
    }
}

// MARK: - Checklist

private struct TransferChecklistCard: View {
    let items: [TransferChecklist.Item]
    let fullEmergencyFund: Bool
    let completedTransfers: Set<UUID>
    let currency: Currency
    let onToggle: (UUID) -> Void

    private var doneCount: Int {
        items.count { completedTransfers.contains($0.id) }
    }

    var body: some View {
        if !items.isEmpty || fullEmergencyFund {
            VStack(alignment: .leading, spacing: Spacing.md) {
                if !items.isEmpty {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Transfers to make".localized)
                            .font(.headline)
                            .accessibilityAddTraits(.isHeader)
                        Spacer()
                        Text(String(localized: "\(doneCount) of \(items.count) done", bundle: .module, comment: "Checklist progress, e.g. 1 of 3 done"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .contentTransition(.numericText())
                    }
                }

                ForEach(items) { item in
                    TransferChecklistRow(
                        item: item,
                        isDone: completedTransfers.contains(item.id),
                        currency: currency,
                        onToggle: { onToggle(item.id) }
                    )
                }

                if fullEmergencyFund {
                    EmergencyFundFullRow()
                }
            }
            .glassCard()
        }
    }
}

private struct TransferChecklistRow: View {
    let item: TransferChecklist.Item
    let isDone: Bool
    let currency: Currency
    let onToggle: () -> Void

    /// Long enough to read, short enough not to linger past the next copy.
    private static let copiedFeedbackDuration: Duration = .seconds(1.5)

    @State private var isCopied = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var iconWidth = ComponentSize.iconContainer

    var body: some View {
        HStack(spacing: Spacing.sm) {
            Button(action: onToggle) {
                HStack(spacing: Spacing.sm) {
                    Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                        .foregroundStyle(isDone ? AnyShapeStyle(DiamerisColors.positive) : AnyShapeStyle(.secondary))
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: iconWidth)

                    details
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .sensoryFeedback(.selection, trigger: isDone)

            CopyAmountButton(isCopied: isCopied, action: copyAmount)
                .accessibilityIdentifier("copyAmount.\(item.accountName)")
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue(isDone ? "Done".localized : "Not done".localized)
        .accessibilityAddTraits(.isToggle)
        .accessibilityAction(.default, onToggle)
        .accessibilityAction(named: "Copy amount".localized, copyAmount)
        .task(id: isCopied) {
            guard isCopied else { return }
            try? await Task.sleep(for: Self.copiedFeedbackDuration)
            withAnimation(SpringPreset.responsive) { isCopied = false }
        }
    }

    private var details: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xxs))
            : AnyLayout(HStackLayout(spacing: Spacing.sm))

        return layout {
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Label {
                    Text(item.accountName)
                        .font(.subheadline)
                        .bold()
                        .strikethrough(isDone, color: .secondary)
                } icon: {
                    Image(systemName: item.accountType.icon)
                        .foregroundStyle(item.accountType.color)
                }
                .labelStyle(.titleAndIcon)

                if let caption {
                    Text(caption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(formatted(item.amount))
                .font(.subheadline)
                .bold()
                .foregroundStyle(DiamerisColors.positive)
        }
    }

    // MARK: Text

    private func formatted(_ amount: Decimal) -> String {
        AmountFormatter.formatForDisplay(amount, currency: currency.rawValue)
    }

    /// What the amount is made of: a breakdown when several kinds of money go to the account,
    /// otherwise the reason for the transfer.
    private var caption: String? {
        if item.isCombined {
            var parts: [String] = []
            if item.savingsAmount > 0 {
                parts.append(String(localized: "\(formatted(item.savingsAmount)) savings", bundle: .module, comment: "Part of a transfer breakdown"))
            }
            if item.expenseAmount > 0 {
                parts.append(String(localized: "\(formatted(item.expenseAmount)) for \(expenseList)", bundle: .module, comment: "Part of a transfer breakdown; second argument lists expense names"))
            }
            if item.remainingAmount > 0 {
                parts.append(String(localized: "\(formatted(item.remainingAmount)) remaining", bundle: .module, comment: "Part of a transfer breakdown: leftover money"))
            }
            return parts.joined(separator: " + ")
        }
        if item.completesEmergencyFund {
            return "Completes fund to 100%!".localized
        }
        if let before = item.progressBefore, let after = item.progressAfter {
            return "\(before.formatted(.percent.precision(.fractionLength(0)))) → \(after.formatted(.percent.precision(.fractionLength(0))))"
        }
        if item.expenseAmount > 0 {
            return String.localized("for \(expenseList)")
        }
        if item.remainingAmount > 0 {
            return "remaining money".localized
        }
        return nil
    }

    private var expenseList: String {
        item.expenseNames.formatted(.list(type: .and))
    }

    private var accessibilityLabel: String {
        [item.accountName, formatted(item.amount), caption].compactMap(\.self).joined(separator: ", ")
    }

    // MARK: Copy

    /// The bare number in the user's format ("1234,56"), which banking apps accept as typed.
    private func copyAmount() {
        UIPasteboard.general.string = AmountFormatter.formatForEditing(item.amount)
        HapticManager.lightTap()
        AccessibilityNotification.Announcement("Copied".localized).post()
        withAnimation(SpringPreset.responsive) { isCopied = true }
    }
}

private struct CopyAmountButton: View {
    let isCopied: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            if isCopied {
                Label("Copied".localized, systemImage: "checkmark")
                    .font(.caption)
                    .bold()
            } else {
                Label("Copy amount".localized, systemImage: "doc.on.doc")
                    .labelStyle(.iconOnly)
            }
        }
        .buttonStyle(.glass)
        .controlSize(.small)
    }
}

private struct EmergencyFundFullRow: View {
    @ScaledMetric(relativeTo: .body) private var iconWidth = ComponentSize.iconContainer

    var body: some View {
        HStack(spacing: Spacing.sm) {
            Image(systemName: AccountType.emergency.icon)
                .font(.body)
                .foregroundStyle(AccountType.emergency.color)
                .frame(width: iconWidth)
                .accessibilityHidden(true)

            Text("Emergency fund full".localized)
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Image(systemName: "checkmark.seal.fill")
                .foregroundStyle(DiamerisColors.positive)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Primary Account Row

private struct PrimaryAccountRow: View {
    let primary: TransferChecklist.Primary
    let currency: Currency

    @ScaledMetric(relativeTo: .body) private var iconWidth = ComponentSize.iconContainer

    var body: some View {
        HStack(spacing: Spacing.sm) {
            Image(systemName: AccountType.primary.icon)
                .font(.body)
                .foregroundStyle(.secondary)
                .frame(width: iconWidth)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(primary.accountName)
                    .font(.subheadline)
                    .bold()

                Text(caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Text(formatted(primary.amount))
                .font(.subheadline)
                .bold()
        }
        .accessibilityElement(children: .combine)
        .glassCard()
    }

    private func formatted(_ amount: Decimal) -> String {
        AmountFormatter.formatForDisplay(amount, currency: currency.rawValue)
    }

    private var caption: String {
        guard primary.remainingAmount > 0 else { return "stays for automatic payments".localized }
        return String(
            localized: "\(formatted(primary.expenseAmount)) for bills + \(formatted(primary.remainingAmount)) remaining",
            bundle: .module,
            comment: "What stays in the primary account"
        )
    }
}

// MARK: - Verification Badge

private struct TransferPlanVerificationBadge: View {
    let isBalanced: Bool
    let shortfall: Decimal
    let currency: Currency

    var body: some View {
        if shortfall > 0 {
            ShortfallWarning(shortfall: shortfall, currency: currency)
        } else if isBalanced {
            HStack(spacing: Spacing.sm) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(DiamerisColors.positive)
                    .accessibilityHidden(true)

                Text("All amounts add up correctly".localized)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(Spacing.sm)
            .frame(maxWidth: .infinity)
            .background(DiamerisColors.positive.opacity(Opacity.faint), in: .rect(cornerRadius: CornerRadius.medium))
        }
    }
}

#Preview {
    let primary = AccountEntry(name: "ING", accountType: .primary, isPrimary: true, currentBalance: 1000)
    let emergency = AccountEntry(name: "Emergency", accountType: .emergency, emergencyMultiplier: 3, currentBalance: 43000)
    let savings = AccountEntry(name: "Vault", accountType: .savings, isPrimarySavings: true, currentBalance: 5200)
    let accounts = [primary, emergency, savings]
    let plan = TransferCalculator.calculate(
        income: 14303,
        expenses: [ExpenseEntry(name: "Rent", amount: 7205, icon: "house.fill")],
        allocation: SavingsAllocationEntry(),
        accounts: accounts,
        remainingDestination: .primarySavings
    )

    TransferPlanStep(
        transferPlan: plan,
        checklist: TransferChecklist(plan: plan, accounts: accounts),
        completedTransfers: [],
        currency: .ron,
        onToggleTransfer: { _ in },
        onConfirm: {}
    )
}
