import Foundation
import SwiftData
import os

/// Snapshot of an account at the time of a monthly record. Stored as JSON inside
/// `MonthlyRecord`, so fields are never renamed; new ones must be optional.
public struct AccountSnapshot: Codable, Sendable {
    public var accountId: UUID
    public var accountName: String
    /// `AccountType.rawValue`.
    public var accountType: String
    public var balanceBefore: Decimal
    public var transferAmount: Decimal
    public var balanceAfter: Decimal

    public init(
        accountId: UUID,
        accountName: String,
        accountType: String,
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

/// A month's income, expenses, savings and transfers, written by New Month (one per calendar
/// month, updated in place on a re-run). Part of the stored schema: keep the class name and
/// stored properties; additions must be optional or have a default. Read it as a Domain
/// `MonthlyPlanRecord` via `toEntry()`.
@Model
public final class MonthlyRecord {
    @Attribute(.unique) public var id: UUID
    /// First day of the month this record represents.
    public var month: Date
    public var incomeAmount: Decimal
    public var totalExpenses: Decimal
    public var totalSavings: Decimal
    public var remainingMoney: Decimal
    /// Whether the user confirmed they made the transfers.
    public var transfersExecuted: Bool
    public var createdAt: Date
    /// Set when a re-run of the same month replaced the plan.
    public var updatedAt: Date? = nil
    /// `RemainingMoneyDestination.rawValue` the plan used.
    public var remainingDestinationRaw: String? = nil

    /// JSON-encoded `[AccountSnapshot]`.
    private var accountSnapshotsData: Data?

    public var accountSnapshots: [AccountSnapshot] {
        get {
            guard let data = accountSnapshotsData else { return [] }
            do {
                return try JSONDecoder().decode([AccountSnapshot].self, from: data)
            } catch {
                Logger.monthlyRecords.error("Decoding account snapshots of \(self.month, privacy: .public) failed: \(error)")
                return []
            }
        }
        set { accountSnapshotsData = Self.encode(newValue) }
    }

    private static func encode(_ snapshots: [AccountSnapshot]) -> Data? {
        do {
            return try JSONEncoder().encode(snapshots)
        } catch {
            Logger.monthlyRecords.error("Encoding account snapshots failed: \(error)")
            return nil
        }
    }

    public init(
        month: Date,
        incomeAmount: Decimal,
        totalExpenses: Decimal,
        totalSavings: Decimal,
        remainingMoney: Decimal,
        transfersExecuted: Bool = false,
        accountSnapshots: [AccountSnapshot] = []
    ) {
        self.id = UUID()
        self.month = month
        self.incomeAmount = incomeAmount
        self.totalExpenses = totalExpenses
        self.totalSavings = totalSavings
        self.remainingMoney = remainingMoney
        self.transfersExecuted = transfersExecuted
        self.createdAt = Date()
        self.accountSnapshotsData = Self.encode(accountSnapshots)
    }
}

// MARK: - Domain Mapping

extension MonthlyRecord {
    convenience init(from entry: MonthlyPlanRecord) {
        self.init(
            month: entry.month,
            incomeAmount: entry.income,
            totalExpenses: entry.totalExpenses,
            totalSavings: entry.totalSavings,
            remainingMoney: entry.remainingMoney,
            transfersExecuted: entry.transfersExecuted
        )
        id = entry.id
        createdAt = entry.plannedAt
        apply(entry)
    }

    /// A re-run of the month: `id` and `createdAt` (when it was first planned) are kept.
    func replacePlan(with entry: MonthlyPlanRecord) {
        apply(entry)
        updatedAt = entry.plannedAt
    }

    private func apply(_ entry: MonthlyPlanRecord) {
        month = entry.month
        incomeAmount = entry.income
        totalExpenses = entry.totalExpenses
        totalSavings = entry.totalSavings
        remainingMoney = entry.remainingMoney
        remainingDestinationRaw = entry.remainingDestination?.rawValue
        transfersExecuted = entry.transfersExecuted
        accountSnapshots = entry.accounts.map(AccountSnapshot.init(from:))
    }

    public func toEntry() -> MonthlyPlanRecord {
        MonthlyPlanRecord(
            id: id,
            month: month,
            income: incomeAmount,
            totalExpenses: totalExpenses,
            totalSavings: totalSavings,
            remainingMoney: remainingMoney,
            remainingDestination: remainingDestinationRaw.flatMap(RemainingMoneyDestination.init(rawValue:)),
            transfersExecuted: transfersExecuted,
            plannedAt: updatedAt ?? createdAt,
            accounts: accountSnapshots.map { $0.toEntry() }
        )
    }
}

extension AccountSnapshot {
    init(from entry: MonthlyAccountSnapshot) {
        self.init(
            accountId: entry.accountId,
            accountName: entry.accountName,
            accountType: entry.accountType.rawValue,
            balanceBefore: entry.balanceBefore,
            transferAmount: entry.transferAmount,
            balanceAfter: entry.balanceAfter
        )
    }

    /// An unknown stored type reads as `.other`, which has no special behaviour.
    func toEntry() -> MonthlyAccountSnapshot {
        MonthlyAccountSnapshot(
            accountId: accountId,
            accountName: accountName,
            accountType: AccountType(rawValue: accountType) ?? .other,
            balanceBefore: balanceBefore,
            transferAmount: transferAmount,
            balanceAfter: balanceAfter
        )
    }
}
