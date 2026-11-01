import Foundation

/// One enabled annual expense, with how long is left until it falls due.
public struct UpcomingBill: Identifiable, Equatable, Sendable {
    /// The expense's id.
    public let id: UUID
    public let name: String
    public let icon: String
    /// The yearly amount.
    public let amount: Decimal
    /// 1 = January … 12 = December; nil when no due month is set.
    public let dueMonth: Int?
    /// Whole months from this month to the due month: 0 = due this month, 11 = due last month
    /// (so next year). Nil without a due month.
    public let monthsUntilDue: Int?
    /// The first day of the month it next falls due.
    public let nextDueDate: Date?
    /// `amount ÷ monthsUntilDue` in whole cents: what to put aside each month, from this month,
    /// to have it ready when due. Nil when due this month or without a due month.
    public let monthlySetAside: Decimal?
    /// The non-primary account its money moves to each month; nil when it stays in primary.
    public let fundingAccountName: String?

    public var isPaidFromPrimary: Bool { fundingAccountName == nil }
}

/// The annual bills coming up, soonest first, and whether any are paid from primary.
///
/// An annual bill paid from primary has its monthly share counted in the plan, but New Month sets
/// primary back to what the month's bills need, so that share never builds up anywhere.
public struct UpcomingBills: Equatable, Sendable {
    /// Bills with a due month, soonest first (ties by name).
    public let dated: [UpcomingBill]
    /// Bills without a due month, by name.
    public let undated: [UpcomingBill]

    public init(
        expenses: [ExpenseEntry],
        accounts: [AccountEntry],
        now: Date,
        calendar: Calendar = .current
    ) {
        let thisMonthStart = MonthlyHistory.monthStart(of: now, calendar: calendar)
        let thisMonth = calendar.component(.month, from: now)
        // Same rule as TransferCalculator: links to primary or to a missing account stay in primary.
        let fundingAccounts = Dictionary(
            accounts.filter { !$0.isPrimary }.map { ($0.id, $0.name) },
            uniquingKeysWith: { first, _ in first }
        )

        let bills = expenses
            .filter { $0.isEnabled && $0.frequency == .annual }
            .map { expense -> UpcomingBill in
                let dueMonth = expense.annualDueMonth
                let monthsUntilDue = dueMonth.map { ($0 - thisMonth + 12) % 12 }
                return UpcomingBill(
                    id: expense.id,
                    name: expense.name,
                    icon: expense.icon,
                    amount: expense.annualAmount,
                    dueMonth: dueMonth,
                    monthsUntilDue: monthsUntilDue,
                    nextDueDate: monthsUntilDue.flatMap {
                        calendar.date(byAdding: .month, value: $0, to: thisMonthStart)
                    },
                    monthlySetAside: monthsUntilDue.flatMap { months in
                        months > 0 ? (expense.annualAmount / Decimal(months)).roundedToCents : nil
                    },
                    fundingAccountName: expense.linkedAccountId.flatMap { fundingAccounts[$0] }
                )
            }

        let byName: (UpcomingBill, UpcomingBill) -> Bool = {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        dated = bills
            .filter { $0.monthsUntilDue != nil }
            .sorted { lhs, rhs in
                let (left, right) = (lhs.monthsUntilDue ?? .max, rhs.monthsUntilDue ?? .max)
                return left == right ? byName(lhs, rhs) : left < right
            }
        undated = bills.filter { $0.monthsUntilDue == nil }.sorted(by: byName)
    }

    public var isEmpty: Bool { dated.isEmpty && undated.isEmpty }

    /// Dated bills, then undated ones.
    public var all: [UpcomingBill] { dated + undated }

    /// Annual bills whose money stays in primary, where it doesn't accumulate.
    public var paidFromPrimary: [UpcomingBill] {
        all.filter(\.isPaidFromPrimary)
    }

    /// Yearly total of `paidFromPrimary`.
    public var paidFromPrimaryTotal: Decimal {
        paidFromPrimary.reduce(0) { $0 + $1.amount }
    }
}
