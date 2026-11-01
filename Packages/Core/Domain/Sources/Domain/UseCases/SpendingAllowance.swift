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
/// payday (`PaydaySchedule.status`). Before this month's payday the money being spent is last
/// month's, so the cycle is last month's plan up to this month's payday; with no plan for last
/// month there is no estimate until payday. The app doesn't track day-to-day spending, so the
/// per-day figure assumes the whole amount is still available: spendable ÷ days left (today
/// included).
public struct SpendingAllowance: Equatable, Sendable {
    public struct UntilPayday: Equatable, Sendable {
        /// When the plan the money comes from was saved (start of day).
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
        /// This month's payday is still ahead and last month wasn't planned: this month's money
        /// hasn't arrived and last month's is unknown, so the estimate starts on payday.
        case waitingForPayday(estimatedPayday: Date)
    }

    /// Free money this month; never negative.
    public let spendable: Decimal
    /// Where the plan sends the remaining money, resolved against the accounts.
    public let remainingDestination: RemainingMoneyDestination
    /// True when the numbers come from a New Month plan (this month's, or last month's before
    /// this month's payday) rather than today's live plan.
    public let isFromRecordedPlan: Bool
    public let timing: Timing

    /// Whether there is remaining money that goes to savings instead of spending.
    public var remainingGoesToSavings: Bool {
        remainingDestination == .primarySavings
    }

    public var untilPayday: UntilPayday? {
        if case .untilPayday(let untilPayday) = timing { untilPayday } else { nil }
    }

    /// Uses this month's recorded plan when there is one; before this month's payday, last
    /// month's; otherwise `livePlan`.
    public static func estimate(
        history: MonthlyHistory,
        livePlan: TransferPlan,
        accounts: [AccountEntry],
        paydayWorkingDay: Int?,
        holidays: PublicHolidays = .romania,
        now: Date = .now,
        calendar: Calendar = .current
    ) -> SpendingAllowance {
        let plan = history.plan(for: now, livePlan: livePlan, calendar: calendar)

        if !plan.isRecorded,
           let schedule = PaydaySchedule(workingDay: paydayWorkingDay, holidays: holidays, calendar: calendar),
           case .upcoming(let payday) = schedule.status(on: now, monthIsPlanned: false),
           let lastMonth = history.record(forMonthBefore: now, calendar: calendar) {
            let lastPlan = MonthPlanFigures(record: lastMonth, liveDestination: livePlan.remainingDestination)
            let resolved = accounts.resolvedRemainingDestination(lastPlan.remainingDestination)
            let spendable = spendableAmount(remainingMoney: lastPlan.remainingMoney, destination: resolved)
            return SpendingAllowance(
                spendable: spendable,
                remainingDestination: resolved,
                isFromRecordedPlan: true,
                timing: .untilPayday(untilPayday(
                    spendable: spendable, cycleStart: lastMonth.plannedAt, payday: payday,
                    schedule: schedule, now: now
                ))
            )
        }

        return estimate(
            remainingMoney: plan.remainingMoney,
            destination: plan.remainingDestination,
            accounts: accounts,
            monthPlannedAt: plan.record?.plannedAt,
            paydayWorkingDay: paydayWorkingDay,
            holidays: holidays,
            now: now,
            calendar: calendar
        )
    }

    /// The estimate for this month's money.
    ///
    /// - Parameter monthPlannedAt: When this month's New Month plan was saved; nil when the month
    ///   isn't planned yet, in which case the money only arrives on this month's payday.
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
                if let monthPlannedAt {
                    timing = .untilPayday(untilPayday(
                        spendable: spendable, cycleStart: monthPlannedAt, payday: payday,
                        schedule: schedule, now: now
                    ))
                } else {
                    // Spreading money that arrives on payday over the days before it would
                    // overstate the daily figure many times over.
                    timing = .waitingForPayday(estimatedPayday: payday)
                }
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

    private static func untilPayday(
        spendable: Decimal,
        cycleStart: Date,
        payday: Date,
        schedule: PaydaySchedule,
        now: Date
    ) -> UntilPayday {
        let daysLeft = schedule.daysLeft(from: now, until: payday)
        return UntilPayday(
            cycleStart: schedule.calendar.startOfDay(for: cycleStart),
            nextPayday: payday,
            daysLeft: daysLeft,
            perDay: (spendable / Decimal(daysLeft)).rounded(scale: 0, mode: .down)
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
