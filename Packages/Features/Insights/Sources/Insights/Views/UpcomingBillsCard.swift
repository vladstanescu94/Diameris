import SwiftUI
import DesignSystem
import Domain
import SharedUI
import Utilities

/// Annual bills by next due date, with what to set aside for each.
struct UpcomingBillsCard: View {
    let bills: UpcomingBills
    let currency: Currency

    var body: some View {
        InsightCard(
            title: Text("Upcoming bills", bundle: .module, comment: "Insights card title: annual expenses coming up"),
            systemImage: "calendar.badge.clock"
        ) {
            if bills.isEmpty {
                CardEmptyState(
                    systemImage: "calendar",
                    title: Text("No annual bills", bundle: .module, comment: "Insights: no annual expenses, title"),
                    message: Text("Annual expenses you add in Expenses show up here with their due month.", bundle: .module, comment: "Insights: no annual expenses, explanation")
                )
            } else {
                if !bills.paidFromPrimary.isEmpty {
                    WarningBanner(
                        String(localized: "Money for bills paid from Primary isn't building up anywhere: New Month resets Primary each month. Link them to a savings account in Expenses so it adds up until they're due.", bundle: .module, comment: "Insights nudge when annual bills have no linked account"),
                        severity: .caution
                    )
                }

                let all = bills.all
                VStack(spacing: Spacing.sm) {
                    ForEach(all) { bill in
                        UpcomingBillRow(bill: bill, currency: currency)
                        if bill.id != all.last?.id {
                            Divider()
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Row

private struct UpcomingBillRow: View {
    let bill: UpcomingBill
    let currency: Currency

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xs))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Spacing.sm))

        layout {
            Image(systemName: bill.icon)
                .foregroundStyle(DiamerisColors.accentSecondary)
                .frame(minWidth: ComponentSize.iconContainer)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(bill.name)
                    .font(.body)
                Text(dueText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if let setAside = bill.monthlySetAside {
                    Text("Set aside \(InsightsFormat.amount(setAside, currency)) a month", bundle: .module, comment: "Insights bill row: suggested monthly saving; the argument is an amount")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                FundingLine(accountName: bill.fundingAccountName)
            }
            .fixedSize(horizontal: false, vertical: true)

            if !dynamicTypeSize.isAccessibilitySize {
                Spacer(minLength: Spacing.xs)
            }

            Text(InsightsFormat.amount(bill.amount, currency))
                .font(.body)
                .bold()
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var dueText: String {
        guard let dueMonth = bill.dueMonth, let monthsUntilDue = bill.monthsUntilDue else {
            return String(localized: "No due month set", bundle: .module, comment: "Insights bill row: annual expense without a due month")
        }
        if monthsUntilDue == 0 {
            return String(localized: "Due this month", bundle: .module, comment: "Insights bill row: annual expense due in the current month")
        }
        let monthName = MonthNames.inSentence(dueMonth) ?? ""
        let relative = InsightsFormat.inMonths(monthsUntilDue)
        return String(localized: "Due in \(monthName), \(relative)", bundle: .module, comment: "Insights bill row; arguments: a month name as used mid-sentence (e.g. March), then a relative time like 'in 4 months'")
    }
}

/// Where the bill's money builds up between payments.
private struct FundingLine: View {
    let accountName: String?

    var body: some View {
        if let accountName {
            Label {
                Text("Builds up in \(accountName)", bundle: .module, comment: "Insights bill row: the account the bill's money moves to; the argument is an account name")
            } icon: {
                Image(systemName: "arrow.down.to.line")
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        } else {
            Label {
                Text("Paid from Primary", bundle: .module, comment: "Insights bill row: the bill has no linked account, so its money stays in the primary account")
                    .foregroundStyle(.secondary)
            } icon: {
                Image(systemName: "exclamationmark.circle")
                    .foregroundStyle(DiamerisColors.warningForeground)
            }
            .font(.footnote)
        }
    }
}

#Preview("Upcoming bills") {
    let vault = AccountEntry(name: "Vault", accountType: .savings)
    ScrollView {
        UpcomingBillsCard(
            bills: UpcomingBills(
                expenses: [
                    ExpenseEntry(name: "Car insurance", amount: 1800, frequency: .annual, icon: "car", linkedAccountId: vault.id, dueMonth: 3),
                    ExpenseEntry(name: "Property tax", amount: 600, frequency: .annual, icon: "house", dueMonth: 11),
                    ExpenseEntry(name: "Web domain", amount: 90, frequency: .annual, icon: "globe"),
                ],
                accounts: [vault],
                now: .now
            ),
            currency: .ron
        )
        .padding()
    }
}
