import Foundation

/// A month's plan as the Dashboard reads it: the plan saved with New Month for that month, or
/// the live plan from today's data when the month hasn't been planned.
///
/// A saved plan wins because the live plan is computed from balances that already include the
/// month's transfers (an emergency fund the transfer just filled would show 0 savings).
public struct MonthPlanFigures: Equatable, Sendable {
    public let income: Decimal
    /// Without the expenses paid into a savings account, which count as savings.
    public let totalExpenses: Decimal
    public let totalSavings: Decimal
    public let remainingMoney: Decimal
    public let remainingDestination: RemainingMoneyDestination
    public let shortfall: Decimal
    /// The New Month record the figures come from; nil when they are the live plan.
    public let record: MonthlyPlanRecord?

    /// - Parameter liveDestination: Used for a record saved before destinations were stored.
    public init(record: MonthlyPlanRecord, liveDestination: RemainingMoneyDestination) {
        income = record.income
        totalExpenses = record.bills
        totalSavings = record.saved
        remainingMoney = record.remainingMoney
        remainingDestination = record.remainingDestination ?? liveDestination
        shortfall = record.shortfall
        self.record = record
    }

    public init(livePlan: TransferPlan) {
        income = livePlan.income
        totalExpenses = livePlan.bills
        totalSavings = livePlan.saved
        remainingMoney = livePlan.remainingMoney
        remainingDestination = livePlan.remainingDestination
        shortfall = livePlan.shortfall
        record = nil
    }
}

extension MonthlyHistory {
    /// The plan for the month containing `date`: its New Month record when there is one,
    /// otherwise `livePlan`.
    public func plan(for date: Date, livePlan: TransferPlan, calendar: Calendar = .current) -> MonthPlanFigures {
        if let record = record(for: date, calendar: calendar) {
            MonthPlanFigures(record: record, liveDestination: livePlan.remainingDestination)
        } else {
            MonthPlanFigures(livePlan: livePlan)
        }
    }
}
