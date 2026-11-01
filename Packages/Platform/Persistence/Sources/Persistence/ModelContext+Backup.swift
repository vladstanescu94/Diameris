import Foundation
import SwiftData
import Domain

// MARK: - Backup & Restore
// A new stored property must be added both here and to `DiamerisBackup`, or it is lost on restore.

public extension ModelContext {

    /// Arrays are sorted, so backing up the same data twice gives the same file.
    func makeBackup(exportedAt: Date = .now, appVersion: String? = nil) throws -> DiamerisBackup {
        let profile = try first(UserProfile.self)
        return DiamerisBackup(
            exportedAt: exportedAt,
            appVersion: appVersion,
            profile: profile.map {
                DiamerisBackup.Profile(
                    name: $0.name,
                    currencyCode: $0.currencyCode,
                    remainingMoneyDestination: $0.remainingMoneyDestinationRaw,
                    createdAt: $0.createdAt,
                    paydayWorkingDay: $0.paydayWorkingDay,
                    paydayReminderEnabled: $0.paydayReminderEnabled
                )
            },
            incomes: try fetch(FetchDescriptor<Income>())
                .sorted { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) }
                .map {
                    DiamerisBackup.Income(
                        id: $0.id, name: $0.name, amount: $0.amount, frequency: $0.frequencyRaw,
                        isActive: $0.isActive, createdAt: $0.createdAt
                    )
                },
            accounts: try fetch(FetchDescriptor<Account>())
                .sorted { ($0.sortOrder, $0.createdAt, $0.id.uuidString) < ($1.sortOrder, $1.createdAt, $1.id.uuidString) }
                .map {
                    DiamerisBackup.Account(
                        id: $0.id, name: $0.name, purpose: $0.purpose, accountType: $0.accountTypeRaw,
                        isPrimary: $0.isPrimary, isPrimarySavings: $0.isPrimarySavings,
                        emergencyMultiplier: $0.emergencyMultiplier, emergencyHardCap: $0.emergencyHardCap,
                        currentBalance: $0.currentBalance, sortOrder: $0.sortOrder, createdAt: $0.createdAt
                    )
                },
            expenses: try fetch(FetchDescriptor<Expense>())
                .sorted { ($0.sortOrder, $0.createdAt, $0.id.uuidString) < ($1.sortOrder, $1.createdAt, $1.id.uuidString) }
                .map {
                    DiamerisBackup.Expense(
                        id: $0.id, name: $0.name, amount: $0.amount, frequency: $0.frequencyRaw, icon: $0.icon,
                        isEnabled: $0.isEnabled, linkedAccountId: $0.linkedAccountId, categoryId: $0.categoryId,
                        notes: $0.notes, sortOrder: $0.sortOrder, createdAt: $0.createdAt, dueMonth: $0.dueMonth
                    )
                },
            customCategories: try fetch(FetchDescriptor<CustomCategory>())
                .sorted { ($0.sortOrder, $0.createdAt, $0.id.uuidString) < ($1.sortOrder, $1.createdAt, $1.id.uuidString) }
                .map {
                    DiamerisBackup.CustomCategory(
                        id: $0.id, name: $0.name, icon: $0.icon, colorHex: $0.colorHex,
                        sortOrder: $0.sortOrder, createdAt: $0.createdAt
                    )
                },
            savingsAllocation: try first(SavingsAllocation.self).map {
                DiamerisBackup.SavingsAllocation(from: $0.toEntry(), createdAt: $0.createdAt)
            },
            monthlyRecords: try fetch(FetchDescriptor<MonthlyRecord>())
                .sorted { ($0.month, $0.id.uuidString) < ($1.month, $1.id.uuidString) }
                .map { record in
                    DiamerisBackup.MonthlyRecord(
                        id: record.id, month: record.month, incomeAmount: record.incomeAmount,
                        totalExpenses: record.totalExpenses, totalSavings: record.totalSavings,
                        remainingMoney: record.remainingMoney, transfersExecuted: record.transfersExecuted,
                        createdAt: record.createdAt, updatedAt: record.updatedAt,
                        remainingDestination: record.remainingDestinationRaw,
                        accountSnapshots: record.accountSnapshots.map {
                            DiamerisBackup.AccountSnapshot(
                                accountId: $0.accountId, accountName: $0.accountName, accountType: $0.accountType,
                                balanceBefore: $0.balanceBefore, transferAmount: $0.transferAmount,
                                balanceAfter: $0.balanceAfter
                            )
                        }
                    )
                }
        )
    }

    /// Replaces every stored model with the backup's contents in a single save. Ids are kept,
    /// so expense → account and expense → category links survive. An invalid backup throws
    /// before anything is touched; any later failure rolls back and leaves the store as it was.
    func restore(from backup: DiamerisBackup) throws {
        try restore(from: backup, afterDeleting: {}, beforeCommit: {})
    }

    /// The hooks let tests fail the restore with the old rows' deletions pending, before and
    /// after the new rows are inserted.
    internal func restore(
        from backup: DiamerisBackup,
        afterDeleting: () throws -> Void,
        beforeCommit: () throws -> Void
    ) throws {
        try backup.validate()
        try allOrNothing {
            try deleteAllModels()
            try afterDeleting()
            insertRows(of: backup)
            try beforeCommit()
        }
    }

    private func insertRows(of backup: DiamerisBackup) {
        if let profile = backup.profile {
            let model = UserProfile(name: profile.name, currencyCode: profile.currencyCode)
            model.remainingMoneyDestinationRaw = profile.remainingMoneyDestination
            model.createdAt = profile.createdAt ?? backup.exportedAt
            model.payday = PaydaySettings(workingDay: profile.paydayWorkingDay, reminderEnabled: profile.paydayReminderEnabled)
            insert(model)
        }
        for income in backup.incomes {
            let model = Income(name: income.name, amount: income.amount)
            model.id = income.id
            model.frequencyRaw = income.frequency
            model.isActive = income.isActive
            model.createdAt = income.createdAt ?? backup.exportedAt
            insert(model)
        }
        for account in backup.accounts {
            let model = Account(
                id: account.id,
                name: account.name,
                purpose: account.purpose,
                isPrimary: account.isPrimary,
                sortOrder: account.sortOrder,
                isPrimarySavings: account.isPrimarySavings,
                emergencyMultiplier: account.emergencyMultiplier,
                emergencyHardCap: account.emergencyHardCap,
                currentBalance: account.currentBalance
            )
            model.accountTypeRaw = account.accountType
            model.createdAt = account.createdAt ?? backup.exportedAt
            insert(model)
        }
        for expense in backup.expenses {
            let model = Expense(
                id: expense.id,
                name: expense.name,
                amount: expense.amount,
                icon: expense.icon,
                linkedAccountId: expense.linkedAccountId,
                categoryId: expense.categoryId,
                notes: expense.notes,
                isEnabled: expense.isEnabled,
                sortOrder: expense.sortOrder,
                dueMonth: expense.dueMonth
            )
            model.frequencyRaw = expense.frequency
            model.createdAt = expense.createdAt ?? backup.exportedAt
            insert(model)
        }
        for category in backup.customCategories {
            let model = CustomCategory(
                id: category.id,
                name: category.name,
                icon: category.icon,
                colorHex: category.colorHex,
                sortOrder: category.sortOrder
            )
            model.createdAt = category.createdAt ?? backup.exportedAt
            insert(model)
        }
        if let allocation = backup.savingsAllocation {
            let entry = allocation.toEntry()
            let model = SavingsAllocation(from: entry)
            model.id = entry.id
            // Raw strings are copied as-is so a value from a newer build isn't rewritten.
            model.allocationModeRaw = allocation.allocationMode
            model.savingsInputModeRaw = allocation.savingsInputMode
            model.splitEmergencyInputModeRaw = allocation.splitEmergencyInputMode
            model.splitSavingsInputModeRaw = allocation.splitSavingsInputMode
            model.createdAt = allocation.createdAt ?? backup.exportedAt
            insert(model)
        }
        for record in backup.monthlyRecords {
            let model = MonthlyRecord(
                month: record.month,
                incomeAmount: record.incomeAmount,
                totalExpenses: record.totalExpenses,
                totalSavings: record.totalSavings,
                remainingMoney: record.remainingMoney,
                transfersExecuted: record.transfersExecuted,
                accountSnapshots: record.accountSnapshots.map {
                    AccountSnapshot(
                        accountId: $0.accountId, accountName: $0.accountName, accountType: $0.accountType,
                        balanceBefore: $0.balanceBefore, transferAmount: $0.transferAmount,
                        balanceAfter: $0.balanceAfter
                    )
                }
            )
            model.id = record.id
            model.createdAt = record.createdAt ?? backup.exportedAt
            model.updatedAt = record.updatedAt
            // Copied as-is so a destination from a newer build isn't dropped.
            model.remainingDestinationRaw = record.remainingDestination
            insert(model)
        }
    }
}
