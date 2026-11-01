import SwiftUI
import DesignSystem
import Domain
import Utilities

/// "≈ 85 RON/day until payday": a rough daily allowance, worded as an estimate because the app
/// doesn't track day-to-day spending. Content, not a control, so it is a tinted card rather
/// than glass. Without a payday it offers to open Settings to set one.
struct SafeToSpendCard: View {
    let allowance: SpendingAllowance
    let currency: Currency
    var onSetPayday: (() -> Void)?

    var body: some View {
        if allowance.untilPayday == nil, let onSetPayday {
            Button(action: onSetPayday) {
                SafeToSpendContent(text: text, showsChevron: true)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(text.accessibilityLabel)
            .accessibilityHint(String(localized: "Opens Settings", bundle: .module, comment: "VoiceOver hint for the set-payday prompt on the Dashboard"))
        } else {
            SafeToSpendContent(text: text, showsChevron: false)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(text.accessibilityLabel)
        }
    }

    private var text: SafeToSpendText {
        SafeToSpendText(allowance: allowance, currency: currency)
    }
}

// MARK: - Content

private struct SafeToSpendContent: View {
    let text: SafeToSpendText
    let showsChevron: Bool

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // At accessibility sizes the icon sits above the text so the text keeps the full width.
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.sm))
            : AnyLayout(HStackLayout(spacing: Spacing.sm))

        layout {
            Image(systemName: "calendar.badge.clock")
                .iconMd()
                .foregroundStyle(DiamerisColors.accentSecondary)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(text.headline)
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                Text(text.detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)

            if showsChevron && !dynamicTypeSize.isAccessibilitySize {
                Image(systemName: "chevron.right")
                    .font(.footnote.bold())
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
        .padding(Spacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DiamerisColors.accentSecondary.opacity(Opacity.faint), in: .rect(cornerRadius: CornerRadius.large))
        .contentShape(.rect(cornerRadius: CornerRadius.large))
    }
}

// MARK: - Wording

/// The card's two lines and its spoken form, so VoiceOver hears "about" instead of "≈".
struct SafeToSpendText {
    let headline: String
    let detail: String
    let accessibilityLabel: String

    init(allowance: SpendingAllowance, currency: Currency) {
        let free = AmountFormatter.formatForDisplay(allowance.spendable, currency: currency.rawValue)
        let freeThisMonth = String(localized: "\(free) free this month", bundle: .module, comment: "Dashboard: estimated money left for spending this month")

        // Nothing to spend: say why instead of showing "≈ 0 RON".
        let nothingToSpend = allowance.remainingGoesToSavings
            ? String(localized: "Your leftover money goes to savings", bundle: .module, comment: "Dashboard: no spending money because the remaining money is saved")
            : String(localized: "Nothing left to spend this month", bundle: .module, comment: "Dashboard: no money left after expenses and savings")
        let hasMoneyToSpend = allowance.spendable > 0

        guard let untilPayday = allowance.untilPayday else {
            headline = hasMoneyToSpend
                ? String(localized: "≈ \(free) free this month", bundle: .module, comment: "Dashboard: estimated money for spending this month, when no payday is set")
                : nothingToSpend
            detail = String(localized: "Set your payday to see how much you can spend each day", bundle: .module, comment: "Dashboard prompt that opens Settings")
            let spokenHeadline = hasMoneyToSpend
                ? String(localized: "About \(free) free this month", bundle: .module, comment: "VoiceOver: estimated money for spending this month")
                : nothingToSpend
            accessibilityLabel = [spokenHeadline, detail].joined(separator: ". ")
            return
        }

        let daysLeft = String(localized: "\(untilPayday.daysLeft) days left", bundle: .module, comment: "Dashboard: days left until payday, today included")

        if hasMoneyToSpend {
            let perDay = AmountFormatter.formatForDisplay(untilPayday.perDay, currency: currency.rawValue)
            headline = String(localized: "≈ \(perDay)/day until payday", bundle: .module, comment: "Dashboard: estimated amount that can be spent per day until payday")
            detail = [daysLeft, freeThisMonth].joined(separator: " · ")
            accessibilityLabel = [
                String(localized: "About \(perDay) a day until payday", bundle: .module, comment: "VoiceOver: estimated amount that can be spent per day until payday"),
                daysLeft,
                freeThisMonth
            ].joined(separator: ", ")
        } else {
            headline = nothingToSpend
            detail = daysLeft
            accessibilityLabel = [headline, daysLeft].joined(separator: ", ")
        }
    }
}

#Preview {
    let accounts = [AccountEntry(name: "ING", accountType: .primary, isPrimary: true)]
    VStack(spacing: Spacing.md) {
        SafeToSpendCard(
            allowance: .estimate(remainingMoney: 1_020, destination: .primary, accounts: accounts, paydayDay: 10),
            currency: .ron
        )
        SafeToSpendCard(
            allowance: .estimate(remainingMoney: 1_020, destination: .primary, accounts: accounts, paydayDay: nil),
            currency: .ron,
            onSetPayday: {}
        )
    }
    .padding()
}
