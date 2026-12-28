import SwiftUI
import DesignSystem
import SharedUI
import Domain
import Utilities

/// The payday design's dashboard: type the salary, see what to send where, then tick it off.
/// Once the month is done the same list stays, to look back at.
struct PaydayDashboard: View {
    let viewModel: DashboardViewModel
    let onMarkTransfersDone: () -> Void
    /// Saves the month; returns false when the save failed.
    let onPlanMonth: (NewMonthCompletionData) -> Bool

    var body: some View {
        if let record = viewModel.monthlyHistory.record(for: .now) {
            PlannedMonth(
                record: record,
                expensesChanged: record.expensesChanged(since: viewModel.transferPlan),
                currency: viewModel.currency,
                onMarkTransfersDone: onMarkTransfersDone,
                onRedo: viewModel.openNewMonthFlow
            )
        } else {
            UnplannedMonth(viewModel: viewModel, onPlanMonth: onPlanMonth)
        }
    }
}

// MARK: - Before the Month Is Planned

private struct UnplannedMonth: View {
    @Bindable var viewModel: DashboardViewModel
    let onPlanMonth: (NewMonthCompletionData) -> Bool

    @State private var showSaveFailed = false

    var body: some View {
        // Same rules as New Month, so both save the same plan for the same salary.
        let draft = NewMonthFlowModel(dashboard: viewModel)

        VStack(spacing: Spacing.md) {
            SalaryCard(
                salary: $viewModel.salaryDraft,
                suggestion: draft.incomeSuggestion,
                currency: viewModel.currency
            )

            if draft.canContinue {
                let plan = draft.plan
                let checklist = draft.checklist

                if plan.shortfall > 0 {
                    ShortfallWarning(shortfall: plan.shortfall, currency: viewModel.currency)
                }

                TransferListCard(title: "To send".localized, items: checklist.items, currency: viewModel.currency)
                PrimaryAccountRow(primary: checklist.primary, currency: viewModel.currency)

                Text("This is a preview. Nothing is saved until you plan the month.".localized)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)

                Button {
                    KeyboardHelper.dismiss()
                    // Nothing to send means there is nothing left to do.
                    showSaveFailed = !onPlanMonth(draft.completionData(transfersExecuted: checklist.items.isEmpty))
                } label: {
                    Text(String(
                        localized: "Plan \(Date.now.formatted(.dateTime.month(.wide)))",
                        bundle: .module,
                        comment: "Button that saves the month's plan; the argument is a month name"
                    ))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Spacing.sm)
                }
                .buttonStyle(.glassProminent)
                .tint(DiamerisColors.accentPrimaryFill)

                if !draft.savingsAccounts.isEmpty {
                    Button("Update savings balances".localized, action: viewModel.openNewMonthFlow)
                        .font(.subheadline)
                        .buttonStyle(.glass)
                }
            }
        }
        .toolbar {
            // The decimal pad has no return key.
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button(
                    String(localized: "Hide Keyboard", bundle: .module, comment: "Keyboard toolbar button in New Month that hides the number pad"),
                    systemImage: "keyboard.chevron.compact.down",
                    action: KeyboardHelper.dismiss
                )
            }
        }
        .alert("Couldn't Save".localized, isPresented: $showSaveFailed) {
            Button("OK".localized, role: .cancel) {}
        } message: {
            Text("Your month couldn't be saved. Your entries are still here, so please try again.".localized)
        }
    }
}

struct SalaryCard: View {
    @Binding var salary: Decimal
    let suggestion: NewMonthStart.IncomeSuggestion?
    let currency: Currency

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            Text("How much did you receive?".localized)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)

            CurrencyAmountField(
                amount: $salary,
                currency: .constant(currency),
                showCurrencyPicker: false,
                accessibilityLabel: "Salary received".localized
            )

            if let suggestion {
                IncomeSuggestionButton(
                    suggestion: suggestion,
                    currency: currency,
                    isApplied: salary == suggestion.amount,
                    action: { salary = suggestion.amount }
                )
            }
        }
        .glassCard()
    }
}

// MARK: - Once the Month Is Planned

private struct PlannedMonth: View {
    let record: MonthlyPlanRecord
    let expensesChanged: Bool
    let currency: Currency
    let onMarkTransfersDone: () -> Void
    let onRedo: () -> Void

    @AppStorage(TickedTransfers.storageKey) private var tickedTransfers = TickedTransfers()

    var body: some View {
        let checklist = TransferChecklist(record: record)

        VStack(spacing: Spacing.md) {
            PlannedMonthHeader(
                month: record.midMonth,
                income: record.income,
                isDone: record.transfersExecuted,
                expensesChanged: expensesChanged,
                currency: currency
            )

            if record.shortfall > 0 {
                ShortfallWarning(shortfall: record.shortfall, currency: currency)
            }

            if record.transfersExecuted {
                TransferListCard(title: "Sent".localized, items: checklist.items, currency: currency)
            } else {
                TransferChecklistCard(
                    items: checklist.items,
                    fullEmergencyFund: false,
                    completedTransfers: tickedTransfers.ids(for: record),
                    currency: currency,
                    onToggle: toggle
                )
            }

            PrimaryAccountRow(primary: checklist.primary, currency: currency)

            if !record.transfersExecuted {
                Button(action: onMarkTransfersDone) {
                    Label("I've made the transfers".localized, systemImage: "checkmark")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, Spacing.sm)
                }
                .buttonStyle(.glassProminent)
                .tint(DiamerisColors.accentPrimaryFill)
            }

            Button(action: onRedo) {
                Label {
                    Text(String(
                        localized: "Redo \(record.midMonth.formatted(.dateTime.month(.wide)))",
                        bundle: .module,
                        comment: "Button that plans the month again; the argument is a month name"
                    ))
                } icon: {
                    Image(systemName: "arrow.counterclockwise")
                }
            }
            .font(.subheadline)
            .buttonStyle(.glass)
        }
    }

    private func toggle(_ id: UUID) {
        withAnimation(SpringPreset.snappy) {
            tickedTransfers.toggle(id, in: record)
        }
    }
}

private struct PlannedMonthHeader: View {
    let month: Date
    let income: Decimal
    let isDone: Bool
    let expensesChanged: Bool
    let currency: Currency

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            Label {
                Text(title)
                    .font(.headline)
            } icon: {
                Image(systemName: isDone ? "checkmark.circle.fill" : "clock")
                    .foregroundStyle(isDone ? DiamerisColors.positive : DiamerisColors.accentSecondary)
            }
            .accessibilityAddTraits(.isHeader)

            LabeledContent(
                "Salary received".localized,
                value: AmountFormatter.formatForDisplay(income, currency: currency.rawValue)
            )
            .font(.subheadline)

            if expensesChanged {
                ExpensesChangedHint(month: month)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }

    private var title: String {
        let monthName = month.formatted(.dateTime.month(.wide))
        return isDone
            ? String(localized: "\(monthName) is done", bundle: .module, comment: "Dashboard title once every transfer is made; the argument is a month name")
            : String(localized: "\(monthName) is planned", bundle: .module, comment: "Dashboard title while the transfers still have to be made; the argument is a month name")
    }
}

// MARK: - Transfer List

/// Transfers to read, not tick: a preview while the salary is typed, or a month already done.
private struct TransferListCard: View {
    let title: String
    let items: [TransferChecklist.Item]
    let currency: Currency

    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: Spacing.md) {
                Text(title)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)

                ForEach(items) { item in
                    TransferDetails(item: item, currency: currency)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(item.spokenSummary(currency: currency))
                }
            }
            .glassCard()
        }
    }
}

#Preview("Before") {
    ScrollView {
        PaydayDashboard(viewModel: .paydayPreview, onMarkTransfersDone: {}, onPlanMonth: { _ in true })
            .padding()
    }
}

#Preview("Done") {
    let viewModel = DashboardViewModel.paydayPreview
    let flow = NewMonthFlowModel(dashboard: viewModel)
    viewModel.monthlyHistory = MonthlyHistory([flow.completionData(transfersExecuted: true).record])

    return ScrollView {
        PaydayDashboard(viewModel: viewModel, onMarkTransfersDone: {}, onPlanMonth: { _ in true })
            .padding()
    }
}

private extension DashboardViewModel {
    static var paydayPreview: DashboardViewModel {
        let viewModel = DashboardViewModel()
        let joint = UUID()
        viewModel.usesPaydayDesign = true
        viewModel.monthlyIncome = 14000
        viewModel.salaryDraft = 14000
        viewModel.remainingMoneyDestination = .personal
        viewModel.accounts = [
            DashboardAccount(id: UUID(), name: "ING", accountType: .primary, isPrimary: true, isPrimarySavings: false, emergencyMultiplier: nil, currentBalance: 0),
            DashboardAccount(id: UUID(), name: "Savings", accountType: .savings, isPrimary: false, isPrimarySavings: true, emergencyMultiplier: nil, currentBalance: 5200),
            DashboardAccount(id: joint, name: "Joint", accountType: .joint, isPrimary: false, isPrimarySavings: false, emergencyMultiplier: nil, currentBalance: 0),
            DashboardAccount(id: UUID(), name: "Personal", accountType: .personal, isPrimary: false, isPrimarySavings: false, emergencyMultiplier: nil, currentBalance: 0)
        ]
        viewModel.expenses = [
            DashboardExpense(id: UUID(), name: "Rent", amount: 3000, icon: "house", linkedAccountId: nil),
            DashboardExpense(id: UUID(), name: "Food", amount: 4000, icon: "cart", linkedAccountId: joint)
        ]
        return viewModel
    }
}
