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
    var sentAmounts: [UUID: Decimal] = [:]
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
                    expenses: transferPlan.bills,
                    availableIncome: transferPlan.availableAfterBills,
                    currency: currency
                )

                if let savingsBoost {
                    SavingsBoostToggle(isOn: savingsBoost, allocation: savingsAllocation)
                }

                TransferChecklistCard(
                    items: checklist.items,
                    fullEmergencyFund: checklist.fullEmergencyFundName != nil,
                    completedTransfers: completedTransfers,
                    sentAmounts: sentAmounts,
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

struct TransferChecklistCard: View {
    let items: [TransferChecklist.Item]
    let fullEmergencyFund: Bool
    let completedTransfers: Set<UUID>
    /// Already sent before this month was replanned, by account id.
    var sentAmounts: [UUID: Decimal] = [:]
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
                        sentAmount: sentAmounts[item.id] ?? 0,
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
    let sentAmount: Decimal
    let isDone: Bool
    let currency: Currency
    let onToggle: () -> Void

    /// Long enough to read, short enough not to linger past the next copy.
    private static let copiedFeedbackDuration: Duration = .seconds(1.5)

    @State private var isCopied = false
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

                    TransferDetails(item: item, sentAmount: sentAmount, currency: currency)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .sensoryFeedback(.selection, trigger: isDone)

            CopyAmountButton(isCopied: isCopied, action: copyAmount)
                .accessibilityIdentifier("copyAmount.\(item.accountName)")
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.spokenSummary(currency: currency, sentAmount: sentAmount))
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

    // MARK: Copy

    /// What is left to send, as a bare number in the user's format ("1234,56"), which banking
    /// apps accept as typed.
    private func copyAmount() {
        UIPasteboard.general.string = AmountFormatter.formatForEditing(max(0, item.amount - sentAmount))
        HapticManager.lightTap()
        AccessibilityNotification.Announcement("Copied".localized).post()
        withAnimation(SpringPreset.responsive) { isCopied = true }
    }
}

/// An account, what the money sent to it is for, and the amount.
struct TransferDetails: View {
    let item: TransferChecklist.Item
    var sentAmount: Decimal = 0
    let currency: Currency

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xxs))
            : AnyLayout(HStackLayout(spacing: Spacing.sm))

        return layout {
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Label {
                    Text(item.accountName)
                        .font(.subheadline)
                        .bold()
                } icon: {
                    Image(systemName: item.accountType.icon)
                        .foregroundStyle(item.accountType.color)
                }
                .labelStyle(.titleAndIcon)

                if let caption = item.caption(currency: currency) {
                    Text(caption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if let sentText = item.sentText(sentAmount, currency: currency) {
                    Text(sentText)
                        .font(.caption)
                        .bold()
                        .foregroundStyle(DiamerisColors.accentSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(AmountFormatter.formatForDisplay(item.amount, currency: currency.rawValue))
                .font(.subheadline)
                .bold()
                .foregroundStyle(DiamerisColors.positive)
        }
    }
}

// MARK: - Transfer Wording

extension TransferChecklist.Item {
    /// What the amount is made of: a breakdown when several kinds of money go to the account,
    /// otherwise the reason for the transfer.
    func caption(currency: Currency) -> String? {
        func formatted(_ amount: Decimal) -> String {
            AmountFormatter.formatForDisplay(amount, currency: currency.rawValue)
        }
        if isCombined {
            var parts: [String] = []
            if savingsAmount > 0 {
                parts.append(String(localized: "\(formatted(savingsAmount)) savings", bundle: .module, comment: "Part of a transfer breakdown"))
            }
            if expenseAmount > 0 {
                parts.append(String(localized: "\(formatted(expenseAmount)) for \(expenseList)", bundle: .module, comment: "Part of a transfer breakdown; second argument lists expense names"))
            }
            if remainingAmount > 0 {
                parts.append(String(localized: "\(formatted(remainingAmount)) remaining", bundle: .module, comment: "Part of a transfer breakdown: leftover money"))
            }
            return parts.joined(separator: " + ")
        }
        if completesEmergencyFund {
            return "Completes fund to 100%!".localized
        }
        if let before = progressBefore, let after = progressAfter {
            return "\(before.formatted(.percent.precision(.fractionLength(0)))) → \(after.formatted(.percent.precision(.fractionLength(0))))"
        }
        if expenseAmount > 0 {
            return String.localized("for \(expenseList)")
        }
        if remainingAmount > 0 {
            return "remaining money".localized
        }
        return nil
    }

    private var expenseList: String {
        expenseNames.formatted(.list(type: .and))
    }

    /// What was already sent before the month was replanned, and what is left to send.
    func sentText(_ sentAmount: Decimal, currency: Currency) -> String? {
        guard sentAmount > 0 else { return nil }
        let sent = AmountFormatter.formatForDisplay(sentAmount, currency: currency.rawValue)
        guard amount > sentAmount else {
            return String(localized: "\(sent) already sent", bundle: .module, comment: "Under a transfer when redoing a month: the amount already sent to that account")
        }
        let left = AmountFormatter.formatForDisplay(amount - sentAmount, currency: currency.rawValue)
        return String(localized: "\(sent) already sent, \(left) to go", bundle: .module, comment: "Under a transfer when redoing a month: the amount already sent and the amount still to send")
    }

    func spokenSummary(currency: Currency, sentAmount: Decimal = 0) -> String {
        [
            accountName,
            AmountFormatter.formatForDisplay(amount, currency: currency.rawValue),
            caption(currency: currency),
            sentText(sentAmount, currency: currency)
        ].compactMap(\.self).joined(separator: ", ")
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

struct EmergencyFundFullRow: View {
    var balance: String?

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

            if let balance {
                Spacer()
                Text(balance)
                    .font(.subheadline)
                    .bold()
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Primary Account Row

struct PrimaryAccountRow: View {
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
