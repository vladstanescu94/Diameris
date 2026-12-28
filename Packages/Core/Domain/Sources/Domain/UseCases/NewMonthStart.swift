import Foundation

/// Where a New Month run starts from.
///
/// A second run in the same month must not start from the balances the first run produced:
/// those already include its transfers, and the new plan would add them again. So a re-run
/// starts from the balances the existing plan started from, and replaces that plan when saved.
public struct NewMonthStart: Equatable, Sendable {

    /// What the salary quick action offers, and why.
    public enum IncomeSuggestion: Equatable, Sendable {
        /// The income of the latest earlier month (or the income on record when there's no history).
        case lastMonth(Decimal)
        /// The income of the plan this run replaces.
        case existingPlan(Decimal)

        public var amount: Decimal {
            switch self {
            case .lastMonth(let amount), .existingPlan(let amount): amount
            }
        }
    }

    /// The month being planned (its first instant).
    public let month: Date
    /// This month's plan, when one was already saved; the run replaces it.
    public let existingPlan: MonthlyPlanRecord?
    /// Step 2's starting balances, by account id.
    public let balances: [UUID: Decimal]
    public let incomeSuggestion: IncomeSuggestion?

    public var isRerun: Bool { existingPlan != nil }

    /// - Parameters:
    ///   - accounts: Every account with its balance on record.
    ///   - incomeOnRecord: The stored monthly income (set by the latest New Month or onboarding).
    public init(
        accounts: [AccountEntry],
        incomeOnRecord: Decimal,
        history: MonthlyHistory,
        now: Date,
        calendar: Calendar = .current
    ) {
        month = MonthlyHistory.monthStart(of: now, calendar: calendar)
        let existing = history.record(for: now, calendar: calendar)
        existingPlan = existing

        // Accounts added after the plan have no snapshot; their balance on record is all there is.
        balances = Dictionary(
            accounts.map { ($0.id, existing?.snapshot(for: $0.id)?.balanceBefore ?? $0.currentBalance) },
            uniquingKeysWith: { first, _ in first }
        )

        if let existing, existing.income > 0 {
            incomeSuggestion = .existingPlan(existing.income)
        } else if let previous = history.latest(before: now, calendar: calendar), previous.income > 0 {
            incomeSuggestion = .lastMonth(previous.income)
        } else if existing == nil, incomeOnRecord > 0 {
            incomeSuggestion = .lastMonth(incomeOnRecord)
        } else {
            incomeSuggestion = nil
        }
    }
}
