import SwiftUI
import DesignSystem
import Domain
import SharedUI
import Utilities

/// The what-if sandbox. Every change recomputes the plan on in-memory copies; nothing is saved.
public struct WhatIfView: View {
    @Bindable var model: WhatIfModel

    public init(model: WhatIfModel) {
        self.model = model
    }

    public var body: some View {
        Form {
            if let before = model.before, let after = model.after {
                Section {
                    WhatIfResults(before: before, after: after, currency: model.currency)
                } header: {
                    Text("Before → after", bundle: .module, comment: "What-if results section header")
                } footer: {
                    Text("Nothing here is saved. The sandbox starts from today's balances and settings.", bundle: .module, comment: "What-if results footer")
                }
            }

            SalarySection(
                salaryChange: $model.scenario.salaryChange,
                scenarioIncome: model.scenarioIncome,
                currency: model.currency
            )

            Section {
                CurrencyAmountField(
                    amount: $model.scenario.extraMonthlyExpense,
                    currency: .constant(model.currency),
                    showCurrencyPicker: false,
                    accessibilityLabel: String(localized: "Extra monthly expense", bundle: .module, comment: "What-if section header: a new monthly expense to try")
                )
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            } header: {
                Text("Extra monthly expense", bundle: .module, comment: "What-if section header: a new monthly expense to try")
            } footer: {
                Text("A new bill, paid from Primary every month.", bundle: .module, comment: "What-if extra expense explanation")
            }

            SavingsRateSection(
                isOverridden: $model.isSavingsRateOverridden,
                savingsRate: $model.savingsRate
            )

            if !model.expenseOptions.isEmpty {
                Section {
                    ForEach(model.expenseOptions) { option in
                        ExpenseToggleRow(
                            option: option,
                            currency: model.currency,
                            isIncluded: Binding(
                                get: { model.isIncluded(option.id) },
                                set: { model.setIncluded($0, expenseId: option.id) }
                            )
                        )
                    }
                } header: {
                    Text("Switch off expenses", bundle: .module, comment: "What-if section header: expenses that can be left out")
                }
            }
        }
        .navigationTitle(Text("What if…", bundle: .module, comment: "Insights card title: the what-if sandbox"))
        .navigationBarTitleDisplayMode(.inline)
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    HapticManager.lightTap()
                    model.reset()
                } label: {
                    Text("Reset", bundle: .module, comment: "What-if: undo every change in the sandbox")
                }
                .disabled(model.scenario.isUnchanged)
            }
        }
    }
}

// MARK: - Results

private struct WhatIfResults: View {
    let before: WhatIfOutcome
    let after: WhatIfOutcome
    let currency: Currency

    var body: some View {
        ComparisonRow(
            title: Text("Monthly savings", bundle: .module, comment: "What-if result row"),
            before: InsightsFormat.amount(before.monthlySavings, currency),
            after: InsightsFormat.amount(after.monthlySavings, currency),
            change: .compare(after.monthlySavings, before.monthlySavings, higherIsBetter: true)
        )
        ComparisonRow(
            title: Text("Left over each month", bundle: .module, comment: "What-if result row: money left after expenses and savings"),
            before: InsightsFormat.amount(before.remainingMoney, currency),
            after: InsightsFormat.amount(after.remainingMoney, currency),
            change: .compare(after.remainingMoney, before.remainingMoney, higherIsBetter: true)
        )
        ComparisonRow(
            title: Text("Saved in \(WhatIfBaseline.projectionMonths) months", bundle: .module, comment: "What-if result row: savings over the next N months; the argument is 12"),
            before: InsightsFormat.amount(before.savedOverProjection, currency),
            after: InsightsFormat.amount(after.savedOverProjection, currency),
            change: .compare(after.savedOverProjection, before.savedOverProjection, higherIsBetter: true)
        )
        ComparisonRow(
            title: Text("Emergency fund full", bundle: .module, comment: "What-if result row: when the emergency fund reaches its target"),
            before: Self.eta(before.emergencyFund),
            after: Self.eta(after.emergencyFund),
            change: Self.etaChange(before.emergencyFund, after.emergencyFund)
        )
        if after.shortfall > 0 {
            WarningBanner(
                String(localized: "Expenses would be \(InsightsFormat.amount(after.shortfall, currency)) a month more than your income.", bundle: .module, comment: "What-if warning; the argument is the monthly shortfall"),
                severity: .critical
            )
        }
    }

    static func eta(_ outlook: EmergencyFundOutlook) -> String {
        switch outlook {
        case .noEmergencyAccount:
            String(localized: "No emergency fund", bundle: .module, comment: "What-if emergency ETA: the user has no emergency account")
        case .noTarget:
            String(localized: "No target", bundle: .module, comment: "What-if emergency ETA: the emergency account has no target")
        case .funded:
            String(localized: "Already full", bundle: .module, comment: "What-if emergency ETA: target reached")
        case let .onTrack(months, _, _, _):
            InsightsFormat.inMonths(months)
        case .notFunded:
            String(localized: "Not filling", bundle: .module, comment: "What-if emergency ETA: the plan adds nothing to it")
        }
    }

    /// Fewer months to a full fund is better; a fund that stops filling is worse.
    static func etaChange(_ before: EmergencyFundOutlook, _ after: EmergencyFundOutlook) -> ComparisonRow.Change {
        switch (before.monthsToTarget, after.monthsToTarget) {
        case let (old?, new?):
            return new == old ? .same : (new < old ? .better : .worse)
        case (_?, nil):
            if case .funded = after { return .better }
            return .worse
        case (nil, _?):
            if case .funded = before { return .worse }
            return .better
        case (nil, nil):
            return .same
        }
    }
}

private struct ComparisonRow: View {
    enum Change: Equatable {
        case same, better, worse

        static func compare(_ new: Decimal, _ old: Decimal, higherIsBetter: Bool) -> Change {
            if new == old { return .same }
            return (new > old) == higherIsBetter ? .better : .worse
        }
    }

    let title: Text
    let before: String
    let after: String
    let change: Change

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) {
                title
                Spacer(minLength: Spacing.xs)
                values
            }
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                title
                values
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(accessibilityValue)
    }

    private var values: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.xxs) {
            if change != .same {
                Text(before)
                    .foregroundStyle(.secondary)
                    .strikethrough()
                Image(systemName: "arrow.right")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(after)
                .bold()
                .foregroundStyle(afterStyle)
        }
        .monospacedDigit()
    }

    private var afterStyle: Color {
        switch change {
        case .same: .primary
        case .better: DiamerisColors.accentSecondary
        case .worse: DiamerisColors.negativeForeground
        }
    }

    private var accessibilityValue: String {
        change == .same
            ? after
            : String(localized: "\(after), was \(before)", bundle: .module, comment: "VoiceOver value for a what-if result; arguments: new value, old value")
    }
}

// MARK: - Salary

private struct SalarySection: View {
    @Binding var salaryChange: Double
    let scenarioIncome: Decimal
    let currency: Currency

    private static let step = 0.05

    var body: some View {
        Section {
            LabeledContent {
                Text(valueText)
                    .monospacedDigit()
            } label: {
                Text("Salary change", bundle: .module, comment: "What-if control: change salary by a percentage")
            }
            .accessibilityHidden(true)

            Slider(value: $salaryChange, in: WhatIfScenario.salaryChangeRange, step: Self.step) {
                Text("Salary change", bundle: .module, comment: "What-if control: change salary by a percentage")
            }
            .accessibilityValue(valueText)
        } header: {
            Text("Salary", bundle: .module, comment: "What-if section header")
        }
    }

    private var valueText: String {
        let percent = InsightsFormat.signedPercent(salaryChange)
        let income = InsightsFormat.amount(scenarioIncome, currency)
        return String(localized: "\(percent) · \(income)", bundle: .module, comment: "What-if salary value; arguments: signed percentage like +10%, resulting salary")
    }
}

// MARK: - Savings Rate

private struct SavingsRateSection: View {
    @Binding var isOverridden: Bool
    @Binding var savingsRate: Double

    private static let step = 0.01

    var body: some View {
        Section {
            Toggle(isOn: $isOverridden) {
                Text("Try a different savings rate", bundle: .module, comment: "What-if toggle: override the savings settings with a percentage")
            }
            if isOverridden {
                LabeledContent {
                    Text(InsightsFormat.percent(savingsRate))
                        .monospacedDigit()
                } label: {
                    Text("Savings rate", bundle: .module, comment: "What-if control label")
                }
                .accessibilityHidden(true)

                Slider(value: $savingsRate, in: WhatIfScenario.savingsRateRange, step: Self.step) {
                    Text("Savings rate", bundle: .module, comment: "What-if control label")
                }
                .accessibilityValue(InsightsFormat.percent(savingsRate))
            }
        } header: {
            Text("Savings", bundle: .module, comment: "What-if section header")
        } footer: {
            Text("A share of what's left after expenses. The emergency fund fills first, then savings.", bundle: .module, comment: "What-if savings rate explanation")
        }
    }
}

// MARK: - Expense Toggle

private struct ExpenseToggleRow: View {
    let option: WhatIfModel.ExpenseOption
    let currency: Currency
    @Binding var isIncluded: Bool

    var body: some View {
        Toggle(isOn: $isIncluded) {
            Label {
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text(option.name)
                    Text("\(InsightsFormat.amount(option.monthlyAmount, currency)) a month", bundle: .module, comment: "What-if expense row: monthly amount")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: option.icon)
                    .foregroundStyle(DiamerisColors.accentSecondary)
            }
        }
    }
}
