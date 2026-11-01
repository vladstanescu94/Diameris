import Foundation
import Observation
import Domain
import Utilities

/// The what-if sandbox: a scenario edited by the controls, and the plan before and after it.
/// Works on in-memory copies only; nothing is written back.
@MainActor
@Observable
public final class WhatIfModel {
    public struct ExpenseOption: Identifiable, Equatable, Sendable {
        public let id: UUID
        public let name: String
        public let icon: String
        public let monthlyAmount: Decimal
    }

    public var scenario = WhatIfScenario() {
        didSet {
            guard scenario != oldValue else { return }
            after = baseline?.outcome(for: scenario)
        }
    }

    public private(set) var currency: Currency = .ron
    public private(set) var before: WhatIfOutcome?
    public private(set) var after: WhatIfOutcome?
    /// Enabled expenses that can be switched off, largest first.
    public private(set) var expenseOptions: [ExpenseOption] = []
    /// The savings rate the current settings amount to; where the rate control starts.
    public private(set) var currentSavingsRate: Double = SavingsAllocationEntry.recommendedPercentage
    public private(set) var currentIncome: Decimal = 0
    public private(set) var nextContributionMonth: Date = .now

    private var baseline: WhatIfBaseline?

    public init() {}

    func load(_ input: InsightsInput, nextContributionMonth: Date) {
        let baseline = WhatIfBaseline(
            income: input.monthlyIncome,
            expenses: input.expenses,
            allocation: input.allocation,
            accounts: input.accounts,
            remainingDestination: input.remainingDestination
        )
        self.baseline = baseline
        currency = input.currency
        currentIncome = input.monthlyIncome
        currentSavingsRate = baseline.currentSavingsRate
        self.nextContributionMonth = nextContributionMonth
        expenseOptions = input.expenses
            .filter { $0.isEnabled && $0.monthlyAmount > 0 }
            .sorted { $0.monthlyAmount > $1.monthlyAmount }
            .map { ExpenseOption(id: $0.id, name: $0.name, icon: $0.icon, monthlyAmount: $0.monthlyAmount) }

        // Keep the user's experiment across data reloads, minus expenses that no longer exist.
        let optionIds = Set(expenseOptions.map(\.id))
        scenario.excludedExpenseIds.formIntersection(optionIds)
        before = baseline.outcome(for: WhatIfScenario())
        after = baseline.outcome(for: scenario)
    }

    public func reset() {
        scenario = WhatIfScenario()
    }

    // MARK: - Control Bindings

    public var isSavingsRateOverridden: Bool {
        get { scenario.savingsRate != nil }
        set { scenario.savingsRate = newValue ? currentSavingsRate : nil }
    }

    /// The override, or the current rate while there is none.
    public var savingsRate: Double {
        get { scenario.savingsRate ?? currentSavingsRate }
        set { scenario.savingsRate = newValue }
    }

    public func isIncluded(_ expenseId: UUID) -> Bool {
        !scenario.excludedExpenseIds.contains(expenseId)
    }

    public func setIncluded(_ included: Bool, expenseId: UUID) {
        if included {
            scenario.excludedExpenseIds.remove(expenseId)
        } else {
            scenario.excludedExpenseIds.insert(expenseId)
        }
    }

    /// The salary the scenario's change gives, for showing next to the percentage.
    public var scenarioIncome: Decimal {
        after?.income ?? currentIncome
    }
}
