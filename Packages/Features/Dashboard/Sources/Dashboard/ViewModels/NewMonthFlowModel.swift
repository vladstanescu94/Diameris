import Foundation
import Observation
import Domain

/// State for New Month: three steps (salary → reconcile → transfer plan), or the same on one page
/// in the payday design.
///
/// Seeded from the dashboard at creation so every step has its values before any `onAppear`
/// runs. A second run in the same month starts from the balances the saved plan started from
/// (`NewMonthStart`), so its transfers aren't counted twice. The transfer plan is always derived
/// from the current inputs, so the plan shown in step 3 and the one handed back are the same.
@MainActor
@Observable
final class NewMonthFlowModel {
    enum Step: Int, CaseIterable {
        case salaryEntry = 1
        case reconcileAccounts
        case transferPlan
    }

    private(set) var step: Step = .salaryEntry

    let start: NewMonthStart

    /// Salary entered in step 1. Starts empty so the focused field takes the new amount; the
    /// suggestion fills it in one tap.
    var income: Decimal = 0

    /// Balances entered in step 2, keyed by account ID.
    var balances: [UUID: Decimal]

    /// Only when boost was on at the start, so a forgotten boost gets noticed each month.
    let offersSavingsBoost: Bool

    var savingsBoostEnabled: Bool

    /// The amount of each transfer the user ticked in step 3, by account id. A tick counts only
    /// while the amount is unchanged: a different amount is a transfer not made yet.
    private(set) var tickedAmounts: [UUID: Decimal]

    @ObservationIgnored private let dashboard: DashboardViewModel
    @ObservationIgnored private let clock: () -> Date

    init(
        dashboard: DashboardViewModel,
        now: Date = .now,
        calendar: Calendar = .current,
        clock: @escaping () -> Date = { .now }
    ) {
        self.dashboard = dashboard
        self.clock = clock
        let start = NewMonthStart(
            accounts: dashboard.makeAccountEntries(),
            incomeOnRecord: dashboard.monthlyIncome,
            history: dashboard.monthlyHistory,
            now: now,
            calendar: calendar
        )
        self.start = start
        var balances = start.balances
        if dashboard.usesPaydayDesign {
            // Their balances aren't asked for, so they hold just this month's money.
            for account in dashboard.accounts where !account.isPrimary && account.accountType.holdsSpending {
                balances[account.id] = 0
            }
            self.income = dashboard.salaryDraft
        }
        self.balances = balances
        // What was already sent stays ticked while its amount is the same.
        self.tickedAmounts = Dictionary(
            uniqueKeysWithValues: dashboard.accounts.compactMap { account in
                let sent = start.existingPlan?.amountSent(to: account.id) ?? 0
                return sent > 0 ? (account.id, sent) : nil
            }
        )
        self.offersSavingsBoost = dashboard.savingsAllocation.isBoostActive
        self.savingsBoostEnabled = dashboard.savingsAllocation.isBoostActive
    }

    var incomeSuggestion: NewMonthStart.IncomeSuggestion? { start.incomeSuggestion }

    func useSuggestedIncome() {
        guard let incomeSuggestion else { return }
        income = incomeSuggestion.amount
    }

    /// Every non-primary account: money may have been spent from any of them (rent out of
    /// Joint, for example), and an unreconciled balance would only ever grow. Primary is
    /// excluded because the plan sets it.
    var reconcilableAccounts: [DashboardAccount] {
        dashboard.accounts.filter { !$0.isPrimary }
    }

    /// The accounts whose balance matters to the plan or the savings total.
    var savingsAccounts: [DashboardAccount] {
        dashboard.accounts.filter(\.accountType.holdsSavings)
    }

    /// Reconciled balance for an account; falls back to where the flow started.
    /// Exposed as a subscript so views can bind to it with `$flow[balanceFor: id]`.
    subscript(balanceFor accountID: UUID) -> Decimal {
        get { balances[accountID] ?? start.balances[accountID] ?? 0 }
        set { balances[accountID] = newValue }
    }

    var plan: TransferPlan {
        dashboard.calculateTransferPlan(
            withIncome: income,
            reconciledBalances: balances,
            boostEnabled: offersSavingsBoost ? savingsBoostEnabled : nil
        )
    }

    /// The plan as transfers to make, one per receiving account.
    var checklist: TransferChecklist {
        TransferChecklist(plan: plan, accounts: dashboard.makeAccountEntries(reconciledBalances: balances))
    }

    var savingsAllocation: SavingsAllocationEntry {
        var allocation = dashboard.savingsAllocation
        if offersSavingsBoost {
            allocation.boostEnabled = savingsBoostEnabled
        }
        return allocation
    }

    var canContinue: Bool {
        switch step {
        case .salaryEntry: income > 0
        case .reconcileAccounts, .transferPlan: true
        }
    }

    var isFirstStep: Bool { step == .salaryEntry }

    func advance() {
        guard canContinue, let next = Step(rawValue: step.rawValue + 1) else { return }
        step = next
    }

    func goBack() {
        guard let previous = Step(rawValue: step.rawValue - 1) else { return }
        step = previous
    }

    // MARK: - Checklist

    func toggleTransfer(_ id: UUID) {
        guard let item = checklist.items.first(where: { $0.id == id }) else { return }
        if isTicked(item) {
            tickedAmounts[id] = nil
        } else {
            tickedAmounts[id] = item.amount
        }
    }

    func isTicked(_ item: TransferChecklist.Item) -> Bool {
        tickedAmounts[item.id] == item.amount
    }

    /// The items ticked at their current amount.
    func completedTransfers(in checklist: TransferChecklist) -> Set<UUID> {
        Set(checklist.items.filter(isTicked).map(\.id))
    }

    /// Ignores ticks left on items a later edit removed from the plan or changed the amount of.
    func allTransfersTicked(in checklist: TransferChecklist) -> Bool {
        checklist.items.allSatisfy(isTicked)
    }

    // MARK: - Redoing a Month

    /// Transfers of the plan being replaced that were already made, by account id.
    var sentAmounts: [UUID: Decimal] {
        Dictionary(
            uniqueKeysWithValues: dashboard.accounts.map { ($0.id, start.existingPlan?.amountSent(to: $0.id) ?? 0) }
        ).filter { $0.value > 0 }
    }

    // MARK: - Completion

    /// Data handed back to the app when the user confirms the plan.
    func completionData(transfersExecuted: Bool) -> NewMonthCompletionData {
        NewMonthCompletionData(
            savingsBoostEnabled: offersSavingsBoost ? savingsBoostEnabled : nil,
            record: MonthlyPlanRecord.planned(
                month: start.month,
                plan: plan,
                accounts: dashboard.makeAccountEntries(),
                reconciledBalances: balances,
                transfersExecuted: transfersExecuted,
                plannedAt: clock()
            )
        )
    }
}
