import SwiftUI
import DesignSystem
import Domain
import Utilities

/// "≈ 85 RON/day until payday": a rough daily allowance, worded as an estimate because both the
/// payday and the spending are estimates. Content, not a control, so it is a tinted card rather
/// than glass. Without a payday it offers to open Settings; once the estimated payday has
/// passed in an unplanned month it offers to plan the month instead.
struct SafeToSpendCard: View {
    let allowance: SpendingAllowance
    let currency: Currency
    var onSetPayday: (() -> Void)?
    var onPlanMonth: (() -> Void)?

    var body: some View {
        if let action {
            Button(action: action.perform) {
                SafeToSpendContent(text: text, showsChevron: true)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(text.accessibilityLabel)
            .accessibilityHint(action.hint)
        } else {
            SafeToSpendContent(text: text, showsChevron: false)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(text.accessibilityLabel)
        }
    }

    private var text: SafeToSpendText {
        SafeToSpendText(allowance: allowance, currency: currency)
    }

    private var action: (perform: () -> Void, hint: String)? {
        switch allowance.timing {
        case .noPayday:
            onSetPayday.map {
                ($0, String(localized: "Opens Settings", bundle: .module, comment: "VoiceOver hint for the set-payday prompt on the Dashboard"))
            }
        case .paydayMayHaveLanded:
            onPlanMonth.map {
                ($0, String(localized: "Opens New Month", bundle: .module, comment: "VoiceOver hint for the plan-this-month prompt on the Dashboard"))
            }
        case .untilPayday, .waitingForPayday:
            nil
        }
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

        switch allowance.timing {
        case .noPayday:
            headline = hasMoneyToSpend
                ? String(localized: "≈ \(free) free this month", bundle: .module, comment: "Dashboard: estimated money for spending this month, when no payday is set")
                : nothingToSpend
            detail = String(localized: "Set your payday to see how much you can spend each day", bundle: .module, comment: "Dashboard prompt that opens Settings")
            let spokenHeadline = hasMoneyToSpend
                ? String(localized: "About \(free) free this month", bundle: .module, comment: "VoiceOver: estimated money for spending this month")
                : nothingToSpend
            accessibilityLabel = [spokenHeadline, detail].joined(separator: ". ")

        case .paydayMayHaveLanded(let estimatedPayday):
            headline = String(localized: "Payday may have landed: plan this month", bundle: .module, comment: "Dashboard prompt that opens New Month once the estimated payday has passed")
            detail = Self.estimatedPayday(estimatedPayday)
            accessibilityLabel = [headline, detail].joined(separator: ". ")

        case .waitingForPayday(let estimatedPayday):
            headline = String(localized: "Your daily estimate starts on payday", bundle: .module, comment: "Dashboard: before this month's payday, with no plan for last month, there is no per-day spending estimate yet")
            detail = Self.estimatedPayday(estimatedPayday)
            accessibilityLabel = [headline, detail].joined(separator: ". ")

        case .untilPayday(let untilPayday):
            let daysLeft = String(localized: "≈ \(untilPayday.daysLeft) days left", bundle: .module, comment: "Dashboard: estimated days left until payday, today included")
            let spokenDaysLeft = String(localized: "\(untilPayday.daysLeft) days left", bundle: .module, comment: "VoiceOver: days left until the estimated payday, today included")

            if hasMoneyToSpend {
                let perDay = AmountFormatter.formatForDisplay(untilPayday.perDay, currency: currency.rawValue)
                headline = String(localized: "≈ \(perDay)/day until payday", bundle: .module, comment: "Dashboard: estimated amount that can be spent per day until payday")
                detail = [daysLeft, freeThisMonth].joined(separator: " · ")
                accessibilityLabel = [
                    String(localized: "About \(perDay) a day until payday", bundle: .module, comment: "VoiceOver: estimated amount that can be spent per day until payday"),
                    spokenDaysLeft,
                    freeThisMonth
                ].joined(separator: ", ")
            } else {
                headline = nothingToSpend
                detail = daysLeft
                accessibilityLabel = [headline, spokenDaysLeft].joined(separator: ", ")
            }
        }
    }

    private static func estimatedPayday(_ date: Date) -> String {
        let day = date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        return String(localized: "Estimated payday: \(day)", bundle: .module, comment: "Dashboard: the estimated payday; a short date like Fri, 6 Nov")
    }
}

#Preview {
    let accounts = [AccountEntry(name: "ING", accountType: .primary, isPrimary: true)]
    VStack(spacing: Spacing.md) {
        SafeToSpendCard(
            allowance: .estimate(remainingMoney: 1_020, destination: .primary, accounts: accounts, paydayWorkingDay: 5),
            currency: .ron,
            onPlanMonth: {}
        )
        SafeToSpendCard(
            allowance: .estimate(remainingMoney: 1_020, destination: .primary, accounts: accounts, paydayWorkingDay: nil),
            currency: .ron,
            onSetPayday: {}
        )
    }
    .padding()
}
