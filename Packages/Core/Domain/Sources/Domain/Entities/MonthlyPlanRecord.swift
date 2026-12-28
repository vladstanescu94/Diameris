import Foundation

/// One month's plan as the user confirmed it in New Month: what came in, where it went, and each
/// account's balance before and after the transfers. The stored form is Persistence's
/// `MonthlyRecord`; this is the plain value every other layer reads.
public struct MonthlyPlanRecord: Identifiable, Equatable, Sendable {
    public let id: UUID
    /// The first instant of the month, in the calendar the plan was made in.
    public var month: Date
    public var income: Decimal
    public var totalExpenses: Decimal
    /// Money allocated to the emergency and savings accounts (not the remaining money).
    public var totalSavings: Decimal
    public var remainingMoney: Decimal
    /// Nil for records saved before the destination was stored.
    public var remainingDestination: RemainingMoneyDestination?
    /// The user said they made every transfer, rather than saving the plan with some pending.
    public var transfersExecuted: Bool
    /// When the plan was last saved: the first run, or the latest re-run of the same month.
    public var plannedAt: Date
    public var accounts: [MonthlyAccountSnapshot]

    public init(
        id: UUID = UUID(),
        month: Date,
        income: Decimal,
        totalExpenses: Decimal,
        totalSavings: Decimal,
        remainingMoney: Decimal,
        remainingDestination: RemainingMoneyDestination?,
        transfersExecuted: Bool,
        plannedAt: Date,
        accounts: [MonthlyAccountSnapshot]
    ) {
        self.id = id
        self.month = month
        self.income = income
        self.totalExpenses = totalExpenses
        self.totalSavings = totalSavings
        self.remainingMoney = remainingMoney
        self.remainingDestination = remainingDestination
        self.transfersExecuted = transfersExecuted
        self.plannedAt = plannedAt
        self.accounts = accounts
    }

    /// How much the month's expenses exceeded income (zero when income covered them).
    public var shortfall: Decimal {
        max(0, totalExpenses - income)
    }

    /// A day well inside the month. `month` is midnight on the 1st in Romania, which is still the
    /// month before in London, so compare and show this instead.
    public var midMonth: Date {
        month.addingTimeInterval(14 * 24 * 60 * 60)
    }

    public func snapshot(for accountId: UUID) -> MonthlyAccountSnapshot? {
        accounts.first { $0.accountId == accountId }
    }

    /// Balances the plan started from: what the user confirmed in step 2 of New Month.
    public var balancesBefore: [UUID: Decimal] {
        Dictionary(accounts.map { ($0.accountId, $0.balanceBefore) }, uniquingKeysWith: { first, _ in first })
    }

    /// Balances once the transfers are made; what New Month stores on the accounts.
    public var balancesAfter: [UUID: Decimal] {
        Dictionary(accounts.map { ($0.accountId, $0.balanceAfter) }, uniquingKeysWith: { first, _ in first })
    }
}

// MARK: - Savings

extension MonthlyPlanRecord {
    /// Everything put aside, including expenses paid into a savings account (see `TransferPlan.saved`).
    public var saved: Decimal { totalSavings + expensesPaidIntoSavings }

    /// Expenses without the money put aside.
    public var bills: Decimal { totalExpenses - expensesPaidIntoSavings }

    /// Worked out from the transfers, so months saved before this distinction count too.
    private var expensesPaidIntoSavings: Decimal {
        guard let remainingDestination else { return 0 }
        let movedToSavings = accounts
            .filter(\.accountType.holdsSavings)
            .reduce(0) { $0 + $1.transferAmount }
        let leftover = remainingDestination == .primarySavings ? remainingMoney : 0
        return max(0, movedToSavings - totalSavings - leftover)
    }
}

// MARK: - Redoing a Month

extension MonthlyPlanRecord {
    /// What was already sent to an account; 0 while the month's transfers are pending.
    public func amountSent(to accountId: UUID) -> Decimal {
        guard transfersExecuted else { return 0 }
        return max(0, snapshot(for: accountId)?.transferAmount ?? 0)
    }

    /// Whether the expenses add up to something else than when the month was planned.
    public func expensesChanged(since livePlan: TransferPlan) -> Bool {
        totalExpenses != livePlan.totalExpenses
    }
}

// MARK: - Account Snapshot

/// One account in a month's plan.
public struct MonthlyAccountSnapshot: Equatable, Sendable {
    public let accountId: UUID
    /// The name at the time of the plan; the account may have been renamed or deleted since.
    public let accountName: String
    public let accountType: AccountType
    /// The balance the plan started from. For primary, the balance on record before the month.
    public let balanceBefore: Decimal
    /// Money moved into the account by the plan. Primary is where the transfers come from, so its
    /// amount is minus everything moved out.
    public let transferAmount: Decimal
    public let balanceAfter: Decimal

    public init(
        accountId: UUID,
        accountName: String,
        accountType: AccountType,
        balanceBefore: Decimal,
        transferAmount: Decimal,
        balanceAfter: Decimal
    ) {
        self.accountId = accountId
        self.accountName = accountName
        self.accountType = accountType
        self.balanceBefore = balanceBefore
        self.transferAmount = transferAmount
        self.balanceAfter = balanceAfter
    }
}

// MARK: - Building a Record

extension MonthlyPlanRecord {
    /// The record New Month saves for `plan`. Balances after the transfers come from
    /// `BalanceReconciler`, and the amounts moved from `TransferChecklist`, so the record holds
    /// exactly what the user was shown.
    ///
    /// - Parameters:
    ///   - accounts: Every account with its balance on record, before the month.
    ///   - reconciledBalances: The balances confirmed in step 2; the plan's starting point.
    public static func planned(
        month: Date,
        plan: TransferPlan,
        accounts: [AccountEntry],
        reconciledBalances: [UUID: Decimal],
        transfersExecuted: Bool,
        plannedAt: Date
    ) -> MonthlyPlanRecord {
        let after = BalanceReconciler.reconcile(
            plan: plan,
            accounts: accounts,
            reconciledBalances: reconciledBalances
        ).balances
        let startingAccounts = accounts.map { account in
            var account = account
            account.currentBalance = reconciledBalances[account.id] ?? account.currentBalance
            return account
        }
        let checklist = TransferChecklist(plan: plan, accounts: startingAccounts)

        let snapshots = startingAccounts.map { account in
            MonthlyAccountSnapshot(
                accountId: account.id,
                accountName: account.name,
                accountType: account.accountType,
                balanceBefore: account.currentBalance,
                transferAmount: account.isPrimary ? -checklist.totalTransferred : checklist.amount(to: account.id),
                balanceAfter: after[account.id] ?? account.currentBalance
            )
        }

        return MonthlyPlanRecord(
            month: month,
            income: plan.income,
            totalExpenses: plan.totalExpenses,
            totalSavings: plan.totalSavings,
            remainingMoney: plan.remainingMoney,
            remainingDestination: plan.remainingDestination,
            transfersExecuted: transfersExecuted,
            plannedAt: plannedAt,
            accounts: snapshots
        )
    }
}
