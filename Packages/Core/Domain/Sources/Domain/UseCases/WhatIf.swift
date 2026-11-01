import Foundation

/// Changes to try against the current plan. The default value changes nothing.
public struct WhatIfScenario: Equatable, Sendable {
    /// Salary change as a fraction: 0.1 = 10% more, -0.2 = 20% less.
    public var salaryChange: Double
    /// A new monthly expense, paid from primary.
    public var extraMonthlyExpense: Decimal
    /// A savings rate (fraction of what's left after expenses) replacing the user's savings
    /// settings; nil keeps them.
    public var savingsRate: Double?
    /// Expenses switched off for the scenario.
    public var excludedExpenseIds: Set<UUID>

    public init(
        salaryChange: Double = 0,
        extraMonthlyExpense: Decimal = 0,
        savingsRate: Double? = nil,
        excludedExpenseIds: Set<UUID> = []
    ) {
        self.salaryChange = salaryChange
        self.extraMonthlyExpense = extraMonthlyExpense
        self.savingsRate = savingsRate
        self.excludedExpenseIds = excludedExpenseIds
    }

    public static let salaryChangeRange: ClosedRange<Double> = -0.5...0.5
    public static let savingsRateRange: ClosedRange<Double> = 0...1

    public var isUnchanged: Bool { self == WhatIfScenario() }
}

/// One month under a scenario, plus where it leads.
public struct WhatIfOutcome: Equatable, Sendable {
    public let income: Decimal
    public let totalExpenses: Decimal
    /// Allocated to the emergency and savings accounts this month.
    public let monthlySavings: Decimal
    public let remainingMoney: Decimal
    public let shortfall: Decimal
    /// Savings allocated over the next `projectionMonths` months, with the emergency fund's
    /// balance growing month by month (so a fund that fills up stops taking its share).
    public let savedOverProjection: Decimal
    public let emergencyFund: EmergencyFundOutlook
}

/// The user's current finances, which scenarios are applied to. Nothing here is written back.
public struct WhatIfBaseline: Sendable {
    public static let projectionMonths = 12

    public let income: Decimal
    public let expenses: [ExpenseEntry]
    public let allocation: SavingsAllocationEntry
    public let accounts: [AccountEntry]
    public let remainingDestination: RemainingMoneyDestination

    public init(
        income: Decimal,
        expenses: [ExpenseEntry],
        allocation: SavingsAllocationEntry,
        accounts: [AccountEntry],
        remainingDestination: RemainingMoneyDestination
    ) {
        self.income = income
        self.expenses = expenses
        self.allocation = allocation
        self.accounts = accounts
        self.remainingDestination = remainingDestination
    }

    /// The share of what's left after expenses that the current settings save, for seeding the
    /// savings-rate control: the effective percentage in percentage mode, otherwise the plan's
    /// savings over available income.
    public var currentSavingsRate: Double {
        if allocation.allocationMode == .prioritized && allocation.savingsInputMode == .percentage {
            return allocation.effectivePercentage
        }
        let plan = plan(for: WhatIfScenario())
        guard plan.availableIncome > 0 else { return 0 }
        return min(1, NSDecimalNumber(decimal: plan.totalSavings / plan.availableIncome).doubleValue)
    }

    public func outcome(for scenario: WhatIfScenario) -> WhatIfOutcome {
        let firstPlan = plan(for: scenario)
        return WhatIfOutcome(
            income: firstPlan.income,
            totalExpenses: firstPlan.totalExpenses,
            monthlySavings: firstPlan.totalSavings,
            remainingMoney: firstPlan.remainingMoney,
            shortfall: firstPlan.shortfall,
            savedOverProjection: projectedSavings(for: scenario),
            emergencyFund: EmergencyFundOutlook(plan: firstPlan, accounts: accounts)
        )
    }

    func plan(for scenario: WhatIfScenario, accounts: [AccountEntry]? = nil) -> TransferPlan {
        TransferCalculator.calculate(
            income: income(for: scenario),
            expenses: expenses(for: scenario),
            allocation: allocation(for: scenario),
            accounts: accounts ?? self.accounts,
            remainingDestination: remainingDestination
        )
    }
}

// MARK: - Applying a Scenario

private extension WhatIfBaseline {
    static let extraExpenseIcon = "plus.circle"

    func income(for scenario: WhatIfScenario) -> Decimal {
        let factor = 1 + min(max(scenario.salaryChange, WhatIfScenario.salaryChangeRange.lowerBound), WhatIfScenario.salaryChangeRange.upperBound)
        return max(0, income * Decimal(rate: factor)).roundedToCents
    }

    func expenses(for scenario: WhatIfScenario) -> [ExpenseEntry] {
        var result = expenses.filter { !scenario.excludedExpenseIds.contains($0.id) }
        if scenario.extraMonthlyExpense > 0 {
            result.append(ExpenseEntry(
                name: "What-if expense",
                amount: scenario.extraMonthlyExpense,
                icon: Self.extraExpenseIcon
            ))
        }
        return result
    }

    /// A savings-rate override is a plain percentage of what's left, so boost is switched off to
    /// keep the rate exactly what was chosen.
    func allocation(for scenario: WhatIfScenario) -> SavingsAllocationEntry {
        guard let rate = scenario.savingsRate else { return allocation }
        var entry = allocation
        entry.allocationMode = .prioritized
        entry.savingsInputMode = .percentage
        entry.percentage = min(max(rate, WhatIfScenario.savingsRateRange.lowerBound), WhatIfScenario.savingsRateRange.upperBound)
        entry.boostEnabled = false
        return entry
    }

    /// Runs the plan month after month on in-memory copies, adding each allocation to its account.
    func projectedSavings(for scenario: WhatIfScenario) -> Decimal {
        var projected = accounts
        var total: Decimal = 0
        for _ in 0..<Self.projectionMonths {
            let plan = plan(for: scenario, accounts: projected)
            total += plan.totalSavings
            for allocation in plan.accountAllocations {
                if let index = projected.firstIndex(where: { $0.id == allocation.accountId }) {
                    projected[index].currentBalance += allocation.amount
                }
            }
        }
        return total
    }
}
