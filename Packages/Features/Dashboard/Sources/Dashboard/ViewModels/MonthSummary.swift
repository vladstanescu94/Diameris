import Foundation
import Domain

/// The Dashboard's monthly summary: the plan the user saved for this month, or the live plan
/// from today's data when the month hasn't been planned yet (Domain's `MonthlyHistory.plan`).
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
    /// The expenses changed after this month was planned, so its transfers may be out of date.
    public let expensesChanged: Bool

    public var hasPendingTransfers: Bool {
        if case .planned(_, _, transfersExecuted: false) = status { true } else { false }
    }
}

extension DashboardViewModel {
    /// - Parameter livePlan: `transferPlan`, when the caller already computed it.
    public func monthSummary(livePlan: TransferPlan? = nil, now: Date = .now, calendar: Calendar = .current) -> MonthSummary {
        let livePlan = livePlan ?? transferPlan
        let plan = monthlyHistory.plan(for: now, livePlan: livePlan, calendar: calendar)
        return MonthSummary(
            income: plan.income,
            expenses: plan.totalExpenses,
            savings: plan.totalSavings,
            remainingMoney: plan.remainingMoney,
            remainingDestination: plan.remainingDestination,
            shortfall: plan.shortfall,
            status: plan.record.map {
                .planned(month: $0.midMonth, plannedAt: $0.plannedAt, transfersExecuted: $0.transfersExecuted)
            } ?? .notPlanned,
            expensesChanged: plan.record?.expensesChanged(since: livePlan) ?? false
        )
    }
}
