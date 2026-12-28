import Foundation

/// A `TransferPlan` as the transfers the user makes in their banking app: one item per receiving
/// account, so an account that gets savings and the remaining money appears once, with the total.
/// Zero-amount transfers are left out.
public struct TransferChecklist: Equatable, Sendable {

    /// Money moved into one account. `id` is the account id.
    public struct Item: Identifiable, Equatable, Sendable {
        public let id: UUID
        public let accountName: String
        public let accountType: AccountType
        /// What to type into the banking app: the sum of the parts below.
        public let amount: Decimal
        public let savingsAmount: Decimal
        public let expenseAmount: Decimal
        public let expenseNames: [String]
        public let remainingAmount: Decimal
        /// Emergency fund progress, before and after this transfer (0–1).
        public let progressBefore: Double?
        public let progressAfter: Double?
        /// This transfer brings the emergency fund to its target.
        public let completesEmergencyFund: Bool

        /// More than one kind of money goes to this account, so its amount needs a breakdown.
        public var isCombined: Bool {
            [savingsAmount, expenseAmount, remainingAmount].count { $0 > 0 } > 1
        }
    }

    /// What the primary account keeps once the transfers are made.
    public struct Primary: Equatable, Sendable {
        public let accountName: String
        /// Kept for the month's bills paid from primary.
        public let expenseAmount: Decimal
        /// Remaining money that stays in primary (by choice, or because no account fills its
        /// destination).
        public let remainingAmount: Decimal

        public var amount: Decimal { expenseAmount + remainingAmount }
    }

    public let items: [Item]
    public let primary: Primary
    /// The emergency account, when it is already at its target and gets nothing this month.
    public let fullEmergencyFundName: String?

    /// - Parameters:
    ///   - accounts: Every account, with the balances the plan was computed from.
    public init(plan: TransferPlan, accounts: [AccountEntry]) {
        var builders: [UUID: ItemBuilder] = [:]
        var order: [UUID] = []

        func add(_ accountId: UUID, name: String, type: AccountType, _ change: (inout ItemBuilder) -> Void) {
            if builders[accountId] == nil {
                builders[accountId] = ItemBuilder(id: accountId, accountName: name, accountType: type)
                order.append(accountId)
            }
            change(&builders[accountId]!)
        }

        for allocation in plan.accountAllocations where allocation.amount > 0 {
            add(allocation.accountId, name: allocation.accountName, type: allocation.accountType) {
                $0.savingsAmount += allocation.amount
                $0.progressBefore = allocation.progressBefore
                $0.progressAfter = allocation.progressAfter
                $0.completesEmergencyFund = allocation.accountType == .emergency && allocation.isComplete
            }
        }

        let accountTypes = Dictionary(accounts.map { ($0.id, $0.accountType) }, uniquingKeysWith: { first, _ in first })
        for transfer in plan.accountExpenseTransfers where transfer.amount > 0 {
            let type = accountTypes[transfer.accountId] ?? .other
            add(transfer.accountId, name: transfer.accountName, type: type) {
                $0.expenseAmount += transfer.amount
                $0.expenseNames += transfer.expenseNames
            }
        }

        var remainingInPrimary: Decimal = 0
        if plan.remainingMoney > 0 {
            if let destination = accounts.remainingMoneyAccount(for: plan.remainingDestination) {
                add(destination.id, name: destination.name, type: destination.accountType) {
                    $0.remainingAmount += plan.remainingMoney
                }
            } else {
                remainingInPrimary = plan.remainingMoney
            }
        }

        items = order.compactMap { builders[$0]?.item }.inTransferOrder

        let primaryAccount = accounts.first { $0.isPrimary }
        primary = Primary(
            accountName: primaryAccount?.name ?? AccountType.primary.displayName,
            expenseAmount: plan.remainsInPrimary,
            remainingAmount: remainingInPrimary
        )

        let emergency = accounts.emergencyAccount
        let emergencyGetsMoney = emergency.map { builders[$0.id] != nil } ?? false
        if let emergency, !emergencyGetsMoney, emergency.isEmergencyComplete(monthlyIncome: plan.income) {
            fullEmergencyFundName = emergency.name
        } else {
            fullEmergencyFundName = nil
        }
    }

    /// The transfers of a saved month. What each amount was made of isn't saved, only the total.
    public init(record: MonthlyPlanRecord) {
        items = record.accounts
            .filter { $0.accountType != .primary && $0.transferAmount > 0 }
            .map {
                var builder = ItemBuilder(id: $0.accountId, accountName: $0.accountName, accountType: $0.accountType)
                builder.recordedAmount = $0.transferAmount
                return builder.item
            }
            .inTransferOrder
        let snapshot = record.accounts.first { $0.accountType == .primary }
        primary = Primary(
            accountName: snapshot?.accountName ?? AccountType.primary.displayName,
            expenseAmount: snapshot?.balanceAfter ?? 0,
            remainingAmount: 0
        )
        fullEmergencyFundName = nil
    }

    public var totalTransferred: Decimal {
        items.reduce(0) { $0 + $1.amount }
    }

    public func amount(to accountId: UUID) -> Decimal {
        items.first { $0.id == accountId }?.amount ?? 0
    }
}

// MARK: - Order

private extension [TransferChecklist.Item] {
    /// Savings first and personal last, so a month reads the same before and after it is saved.
    var inTransferOrder: Self {
        func rank(_ type: AccountType) -> Int {
            switch type {
            case .emergency: 0
            case .savings: 1
            case .primary, .joint, .other: 2
            case .personal: 3
            }
        }
        return sorted { rank($0.accountType) < rank($1.accountType) }
    }
}

// MARK: - Builder

private struct ItemBuilder {
    let id: UUID
    let accountName: String
    let accountType: AccountType
    var savingsAmount: Decimal = 0
    var expenseAmount: Decimal = 0
    var expenseNames: [String] = []
    var remainingAmount: Decimal = 0
    var progressBefore: Double?
    var progressAfter: Double?
    var completesEmergencyFund = false
    /// A saved month's total, when its parts aren't known.
    var recordedAmount: Decimal = 0

    var item: TransferChecklist.Item {
        TransferChecklist.Item(
            id: id,
            accountName: accountName,
            accountType: accountType,
            amount: savingsAmount + expenseAmount + remainingAmount + recordedAmount,
            savingsAmount: savingsAmount,
            expenseAmount: expenseAmount,
            expenseNames: expenseNames,
            remainingAmount: remainingAmount,
            progressBefore: progressBefore,
            progressAfter: progressAfter,
            completesEmergencyFund: completesEmergencyFund
        )
    }
}
