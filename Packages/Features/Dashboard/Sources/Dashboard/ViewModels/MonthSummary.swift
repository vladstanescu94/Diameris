import Foundation
import Domain

/// The Dashboard's monthly summary: the plan the user saved for this month, or the live plan
/// from today's data when the month hasn't been planned yet.
///
/// A saved plan wins because the live plan is computed from balances that already include the
/// month's transfers (an emergency fund the transfer just filled would show 0 savings).
public struct MonthSummary: Equatable, Sendable {
    public enum Status: Equatable, Sendable {
        case planned(month: Date, plannedAt: Date, transfersExecuted: Bool)
        case notPlanned
    }

    public let income: Decimal
    public let expenses: Decimal
    public let savings: Decimal
    public let remainingMoney: Decimal
    public let remainingDestination: RemainingMoneyDestination
    public let shortfall: Decimal
    public let status: Status
}

extension DashboardViewModel {
    /// - Parameter livePlan: `transferPlan`, when the caller already computed it.
    public func monthSummary(livePlan: TransferPlan? = nil, now: Date = .now, calendar: Calendar = .current) -> MonthSummary {
        if let record = monthlyHistory.record(for: now, calendar: calendar) {
            return MonthSummary(
                income: record.income,
                expenses: record.totalExpenses,
                savings: record.totalSavings,
                remainingMoney: record.remainingMoney,
                remainingDestination: record.remainingDestination ?? remainingMoneyDestination,
                shortfall: record.shortfall,
                status: .planned(month: record.month, plannedAt: record.plannedAt, transfersExecuted: record.transfersExecuted)
            )
        }
        let plan = livePlan ?? transferPlan
        return MonthSummary(
            income: plan.income,
            expenses: plan.totalExpenses,
            savings: plan.totalSavings,
            remainingMoney: plan.remainingMoney,
            remainingDestination: plan.remainingDestination,
            shortfall: plan.shortfall,
            status: .notPlanned
        )
    }
}
