import Foundation

/// A rough "how much can I spend" estimate for the Dashboard.
///
/// **Spendable** is the month's remaining money (after expenses and savings) unless it is sent
/// to savings. Remaining money sent to the personal account, or kept in primary, is free to spend;
/// remaining money sent to the primary savings account is not. A destination no account fills
/// counts as kept in primary, as `BalanceReconciler` leaves that money there and Settings
/// resolves the destination to `.primary`. Money transferred for linked expenses (e.g. to Joint)
/// pays bills and is never spendable.
///
/// The app doesn't track day-to-day spending, so the per-day figure assumes the whole amount is
/// still available: spendable ÷ days left until the next payday (today included).
public struct SpendingAllowance: Equatable, Sendable {
    public struct UntilPayday: Equatable, Sendable {
        public let nextPayday: Date
        /// Today included; at least 1.
        public let daysLeft: Int
        /// Rounded down to whole currency units, so the estimate never overstates.
        public let perDay: Decimal
    }

    /// Free money this month; never negative.
    public let spendable: Decimal
    /// Where the plan sends the remaining money, resolved against the accounts.
    public let remainingDestination: RemainingMoneyDestination
    /// True when the numbers come from this month's New Month plan rather than today's live plan.
    public let isFromRecordedPlan: Bool
    /// Nil when no payday is set.
    public let untilPayday: UntilPayday?

    /// Whether there is remaining money that goes to savings instead of spending.
    public var remainingGoesToSavings: Bool {
        remainingDestination == .primarySavings
    }

    /// Uses this month's recorded plan when there is one, otherwise `livePlan`.
    public static func estimate(
        history: MonthlyHistory,
        livePlan: TransferPlan,
        accounts: [AccountEntry],
        paydayDay: Int?,
        now: Date = .now,
        calendar: Calendar = .current
    ) -> SpendingAllowance {
        let record = history.record(for: now, calendar: calendar)
        return estimate(
            remainingMoney: record?.remainingMoney ?? livePlan.remainingMoney,
            destination: record?.remainingDestination ?? livePlan.remainingDestination,
            accounts: accounts,
            isFromRecordedPlan: record != nil,
            paydayDay: paydayDay,
            now: now,
            calendar: calendar
        )
    }

    public static func estimate(
        remainingMoney: Decimal,
        destination: RemainingMoneyDestination,
        accounts: [AccountEntry],
        isFromRecordedPlan: Bool = false,
        paydayDay: Int?,
        now: Date = .now,
        calendar: Calendar = .current
    ) -> SpendingAllowance {
        let resolved = accounts.resolvedRemainingDestination(destination)
        let spendable = spendableAmount(remainingMoney: remainingMoney, destination: resolved)

        let untilPayday = PaydaySchedule(day: paydayDay, calendar: calendar).map { schedule in
            let daysLeft = schedule.daysLeft(from: now)
            return UntilPayday(
                nextPayday: schedule.nextPayday(after: now),
                daysLeft: daysLeft,
                perDay: (spendable / Decimal(daysLeft)).rounded(scale: 0, mode: .down)
            )
        }

        return SpendingAllowance(
            spendable: spendable,
            remainingDestination: resolved,
            isFromRecordedPlan: isFromRecordedPlan,
            untilPayday: untilPayday
        )
    }

    /// `destination` must already be resolved against the accounts.
    static func spendableAmount(remainingMoney: Decimal, destination: RemainingMoneyDestination) -> Decimal {
        guard remainingMoney > 0 else { return 0 }
        switch destination {
        case .primarySavings: return 0
        case .personal, .primary: return remainingMoney
        }
    }
}
