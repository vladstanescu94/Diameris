import SwiftUI
import DesignSystem
import Domain
import Utilities

/// "Where you stand": months of runway and the emergency fund's outlook.
struct StandingCard: View {
    let standing: FinancialStanding
    let nextContributionMonth: Date
    let currency: Currency

    var body: some View {
        InsightCard(
            title: Text("Where you stand", bundle: .module, comment: "Insights card title: runway and emergency fund"),
            systemImage: "figure.stand"
        ) {
            RunwaySummary(
                runwayMonths: standing.runwayMonths,
                cushion: standing.cushion,
                currency: currency
            )

            Divider()

            EmergencyFundSummary(
                outlook: standing.emergencyFund,
                balance: standing.emergencyBalance ?? 0,
                nextContributionMonth: nextContributionMonth,
                currency: currency
            )
        }
    }
}

// MARK: - Runway

private struct RunwaySummary: View {
    let runwayMonths: Double?
    let cushion: Decimal
    let currency: Currency

    var body: some View {
        if let runwayMonths, cushion > 0 {
            let months = InsightsFormat.oneDecimal(runwayMonths)
            let cushionText = InsightsFormat.amount(cushion, currency)
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text("\(months) months", bundle: .module, comment: "Insights headline: how many months of expenses savings cover; the argument is a number like 4.2")
                    .font(.largeTitle)
                    .bold()
                    .fontDesign(.rounded)
                    .accessibilityHidden(true)
                Text("You could cover \(months) months of expenses with the \(cushionText) in your emergency fund and savings.", bundle: .module, comment: "Insights runway sentence; arguments: number of months like 4.2, then an amount like 21,000 RON")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else if runwayMonths == nil {
            Text("Add your expenses to see how many months your savings would cover.", bundle: .module, comment: "Insights runway when there are no expenses")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            Text("Nothing is set aside in emergency or savings accounts yet, so there's no cushion for your expenses.", bundle: .module, comment: "Insights runway when emergency and savings balances are zero")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Emergency Fund

private struct EmergencyFundSummary: View {
    let outlook: EmergencyFundOutlook
    let balance: Decimal
    let nextContributionMonth: Date
    let currency: Currency

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Label {
                Text("Emergency fund", bundle: .module, comment: "Insights: emergency fund subsection title")
                    .font(.subheadline)
                    .bold()
            } icon: {
                Image(systemName: "shield.fill")
                    .foregroundStyle(DiamerisColors.warningForeground)
            }

            if let target {
                ProgressView(value: progress(towards: target))
                    .tint(DiamerisColors.accentSecondary)
                    .accessibilityHidden(true)
                Text("\(InsightsFormat.amount(balance, currency)) of \(InsightsFormat.amount(target, currency))", bundle: .module, comment: "Emergency fund balance of its target, e.g. 12,000 RON of 30,000 RON")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Text(message)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private var target: Decimal? {
        switch outlook {
        case let .funded(target): target
        case let .onTrack(_, _, _, target): target
        case let .notFunded(_, target): target
        case .noEmergencyAccount, .noTarget: nil
        }
    }

    private func progress(towards target: Decimal) -> Double {
        guard target > 0 else { return 0 }
        let ratio = NSDecimalNumber(decimal: balance / target).doubleValue
        return min(1, max(0, ratio))
    }

    private var message: String {
        switch outlook {
        case .noEmergencyAccount:
            return String(localized: "You don't have an emergency fund account yet. Add one in Settings to build a safety net.", bundle: .module, comment: "Insights: no emergency account")
        case .noTarget:
            return String(localized: "Your emergency fund has no target yet. Set one in Settings to see when it will be full.", bundle: .module, comment: "Insights: emergency account without a target multiplier")
        case .funded:
            return String(localized: "It has reached its target.", bundle: .module, comment: "Insights: emergency fund has reached its target")
        case let .onTrack(months, contribution, remaining, _):
            let remainingText = InsightsFormat.amount(remaining, currency)
            if months == 1 {
                return String(localized: "Your next New Month fills it: \(remainingText) to go.", bundle: .module, comment: "Insights: emergency fund fills with the next monthly plan; the argument is the amount still missing")
            }
            let monthsFromNow = InsightsFormat.inMonths(months)
            let completion = InsightsFormat.monthYear(
                outlook.completionMonth(startingIn: nextContributionMonth) ?? nextContributionMonth
            )
            let contributionText = InsightsFormat.amount(contribution, currency)
            return String(localized: "Full around \(completion) (\(monthsFromNow)), adding \(contributionText) a month.", bundle: .module, comment: "Insights: emergency fund ETA; arguments: a month and year like March 2027, a relative time like 'in 4 months', a monthly amount")
        case let .notFunded(remaining, _):
            let remainingText = InsightsFormat.amount(remaining, currency)
            return String(localized: "Your plan doesn't add anything to it right now, with \(remainingText) still to go.", bundle: .module, comment: "Insights: emergency fund receives nothing from the plan; the argument is the amount missing")
        }
    }
}

#Preview("Where you stand") {
    ScrollView {
        StandingCard(
            standing: FinancialStanding(
                income: 14000,
                expenses: [ExpenseEntry(name: "Rent", amount: 5000, icon: "house")],
                allocation: SavingsAllocationEntry(),
                accounts: [
                    AccountEntry(name: "ING", accountType: .primary, isPrimary: true),
                    AccountEntry(name: "Emergency", accountType: .emergency, emergencyMultiplier: 3, currentBalance: 18000),
                    AccountEntry(name: "Savings", accountType: .savings, isPrimarySavings: true, currentBalance: 3000),
                ],
                remainingDestination: .primary
            ),
            nextContributionMonth: .now,
            currency: .ron
        )
        .padding()
    }
}
