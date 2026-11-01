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
/// The pay cycle runs from this month's New Month plan (else today) to the estimated next
/// payday (`PaydaySchedule.status`). The app doesn't track day-to-day spending, so the per-day
/// figure assumes the whole amount is still available: spendable ÷ days left (today included).
public struct SpendingAllowance: Equatable, Sendable {
    public struct UntilPayday: Equatable, Sendable {
        /// When this month's plan was saved, else today (start of day).
        public let cycleStart: Date
        /// The estimated next payday (start of day).
        public let nextPayday: Date
        /// Today included; at least 1.
        public let daysLeft: Int
        /// Rounded down to whole currency units, so the estimate never overstates.
        public let perDay: Decimal
    }

    public enum Timing: Equatable, Sendable {
        case noPayday
        case untilPayday(UntilPayday)
        /// The estimated payday is today or past and the month isn't planned: there's no
        /// meaningful per-day figure until the user plans the month.
        case paydayMayHaveLanded(estimatedPayday: Date)
    }

    /// Free money this month; never negative.
    public let spendable: Decimal
    /// Where the plan sends the remaining money, resolved against the accounts.
    public let remainingDestination: RemainingMoneyDestination
    /// True when the numbers come from this month's New Month plan rather than today's live plan.
    public let isFromRecordedPlan: Bool
    public let timing: Timing

    /// Whether there is remaining money that goes to savings instead of spending.
    public var remainingGoesToSavings: Bool {
        remainingDestination == .primarySavings
    }

    public var untilPayday: UntilPayday? {
        if case .untilPayday(let untilPayday) = timing { untilPayday } else { nil }
    }

    /// Uses this month's recorded plan when there is one, otherwise `livePlan`.
    public static func estimate(
        history: MonthlyHistory,
        livePlan: TransferPlan,
        accounts: [AccountEntry],
        paydayWorkingDay: Int?,
        holidays: PublicHolidays = .romania,
        now: Date = .now,
        calendar: Calendar = .current
    ) -> SpendingAllowance {
        let record = history.record(for: now, calendar: calendar)
        return estimate(
            remainingMoney: record?.remainingMoney ?? livePlan.remainingMoney,
            destination: record?.remainingDestination ?? livePlan.remainingDestination,
            accounts: accounts,
            monthPlannedAt: record?.plannedAt,
            paydayWorkingDay: paydayWorkingDay,
            holidays: holidays,
            now: now,
            calendar: calendar
        )
    }

    /// - Parameter monthPlannedAt: When this month's New Month plan was saved; nil when the month
    ///   isn't planned yet.
    public static func estimate(
        remainingMoney: Decimal,
        destination: RemainingMoneyDestination,
        accounts: [AccountEntry],
        monthPlannedAt: Date? = nil,
        paydayWorkingDay: Int?,
        holidays: PublicHolidays = .romania,
        now: Date = .now,
        calendar: Calendar = .current
    ) -> SpendingAllowance {
        let resolved = accounts.resolvedRemainingDestination(destination)
        let spendable = spendableAmount(remainingMoney: remainingMoney, destination: resolved)

        let timing: Timing
        if let schedule = PaydaySchedule(workingDay: paydayWorkingDay, holidays: holidays, calendar: calendar) {
            switch schedule.status(on: now, monthIsPlanned: monthPlannedAt != nil) {
            case .mayHaveLanded(let payday):
                timing = .paydayMayHaveLanded(estimatedPayday: payday)
            case .upcoming(let payday):
                let daysLeft = schedule.daysLeft(from: now, until: payday)
                timing = .untilPayday(UntilPayday(
                    cycleStart: calendar.startOfDay(for: monthPlannedAt ?? now),
                    nextPayday: payday,
                    daysLeft: daysLeft,
                    perDay: (spendable / Decimal(daysLeft)).rounded(scale: 0, mode: .down)
                ))
            }
        } else {
            timing = .noPayday
        }

        return SpendingAllowance(
            spendable: spendable,
            remainingDestination: resolved,
            isFromRecordedPlan: monthPlannedAt != nil,
            timing: timing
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
