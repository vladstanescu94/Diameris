import Foundation

/// When the emergency fund reaches its target if every month allocates what `plan` does.
///
/// The target is `AccountEntry.emergencyTarget` at the plan's income, and the monthly contribution
/// is the plan's emergency allocation from `TransferCalculator`. Both allocation modes give the
/// emergency fund the same amount every month until the last one, which only tops it up, so the
/// number of months is `remaining ÷ contribution` rounded up.
public enum EmergencyFundOutlook: Equatable, Sendable {
    case noEmergencyAccount
    /// The account has no multiplier, or there is no income to size the target from.
    case noTarget
    case funded(target: Decimal)
    case onTrack(months: Int, monthlyContribution: Decimal, remaining: Decimal, target: Decimal)
    /// Short of the target, but the plan sends it nothing (no savings left, or split mode gives it 0).
    case notFunded(remaining: Decimal, target: Decimal)

    public init(plan: TransferPlan, accounts: [AccountEntry]) {
        guard let account = accounts.emergencyAccount else {
            self = .noEmergencyAccount
            return
        }
        guard let target = account.emergencyTarget(monthlyIncome: plan.income), target > 0 else {
            self = .noTarget
            return
        }
        let remaining = target - account.currentBalance
        guard remaining > 0 else {
            self = .funded(target: target)
            return
        }
        let contribution = plan.emergencyAllocation?.amount ?? 0
        guard contribution > 0 else {
            self = .notFunded(remaining: remaining, target: target)
            return
        }
        let months = (remaining / contribution).rounded(scale: 0, mode: .up)
        self = .onTrack(
            months: NSDecimalNumber(decimal: months).intValue,
            monthlyContribution: contribution,
            remaining: remaining,
            target: target
        )
    }

    /// Months of contributions still needed; nil unless `.onTrack`.
    public var monthsToTarget: Int? {
        if case let .onTrack(months, _, _, _) = self { return months }
        return nil
    }

    /// The month the last contribution lands, when contributions start in `firstMonth`.
    public func completionMonth(startingIn firstMonth: Date, calendar: Calendar = .current) -> Date? {
        guard let months = monthsToTarget else { return nil }
        let start = MonthlyHistory.monthStart(of: firstMonth, calendar: calendar)
        return calendar.date(byAdding: .month, value: months - 1, to: start)
    }
}

// MARK: - Next Contribution

extension MonthlyHistory {
    /// The first month whose New Month hasn't run yet: this month, or next month once this
    /// month is planned (its transfers are already in the balances).
    public func nextUnplannedMonth(after now: Date, calendar: Calendar = .current) -> Date {
        let thisMonth = Self.monthStart(of: now, calendar: calendar)
        guard record(for: now, calendar: calendar) != nil else { return thisMonth }
        return calendar.date(byAdding: .month, value: 1, to: thisMonth) ?? thisMonth
    }
}
