import Foundation
import SwiftData
import Domain

public enum PersistenceError: Error, Equatable {
    case notFound(UUID)
    case accountTypeNotAllowed(AccountType)
}

/// Every `@Model` type, shared by the app container, tests and `deleteAllData()`.
/// Entities are keyed by class name: never rename or remove one (the store would fail to open).
public enum PersistenceSchema {
    public static let models: [any PersistentModel.Type] = [
        UserProfile.self,
        Income.self,
        Expense.self,
        Account.self,
        SavingsAllocation.self,
        MonthlyRecord.self,
        CustomCategory.self
    ]
}

// MARK: - Write Operations
// Each operation saves once; on any failure the context is rolled back and the error rethrown.

public extension ModelContext {

    // MARK: Onboarding

    /// Replaces the profile, income, expenses, accounts, allocation and categories with the
    /// onboarding result, so a re-run never leaves two profiles or duplicate accounts behind.
    /// Earlier months are kept, and so is the payday, which onboarding doesn't ask for.
    func saveOnboarding(_ result: OnboardingResult) throws {
        try allOrNothing {
            let payday = try first(UserProfile.self)?.payday ?? PaydaySettings()
            for model in PersistenceSchema.models where ObjectIdentifier(model) != ObjectIdentifier(MonthlyRecord.self) {
                try deleteAll(model)
            }

            let profile = UserProfile(
                name: result.name,
                currencyCode: result.currencyCode,
                remainingMoneyDestination: result.remainingMoneyDestination
            )
            profile.payday = payday
            insert(profile)
            insert(Income(name: result.incomeName, amount: result.monthlyIncome, frequency: .monthly))
            for (index, entry) in result.expenses.enumerated() {
                insert(Expense(from: entry, sortOrder: index))
            }
            for (index, entry) in result.accounts.enumerated() {
                insert(Account(from: entry, sortOrder: index))
            }
            insert(SavingsAllocation(from: result.savingsAllocation))
            if let record = result.monthlyRecord {
                try upsertMonthlyRecord(record)
            }
        }
    }

    func deleteAllData() throws {
        try allOrNothing {
            try deleteAllModels()
        }
    }

    // MARK: Expenses

    func insertExpense(_ entry: ExpenseEntry) throws {
        insert(Expense(from: entry))
        try commit()
    }

    func updateExpense(_ entry: ExpenseEntry) throws {
        let expense = try existingExpense(id: entry.id)
        expense.name = entry.name
        expense.amount = entry.amount
        expense.frequency = entry.frequency
        expense.icon = entry.icon
        expense.categoryId = entry.categoryId
        expense.linkedAccountId = entry.linkedAccountId
        expense.isEnabled = entry.isEnabled
        expense.notes = entry.notes
        expense.dueMonth = entry.dueMonth
        try commit()
    }

    func setExpenseEnabled(id: UUID, isEnabled: Bool) throws {
        try existingExpense(id: id).isEnabled = isEnabled
        try commit()
    }

    /// Deleting an id that no longer exists is a no-op.
    func deleteExpense(id: UUID) throws {
        guard let expense = try first(Expense.self, where: #Predicate { $0.id == id }) else { return }
        delete(expense)
        try commit()
    }

    // MARK: Custom Categories

    func insertCustomCategory(id: UUID, name: String, icon: String, colorHex: String) throws {
        insert(CustomCategory(id: id, name: name, icon: icon, colorHex: colorHex))
        try commit()
    }

    /// Also uncategorizes the category's expenses, so none keeps pointing at a deleted id.
    func deleteCustomCategory(id: UUID) throws {
        guard let category = try first(CustomCategory.self, where: #Predicate { $0.id == id }) else { return }
        try allOrNothing {
            delete(category)
            for expense in try fetch(FetchDescriptor<Expense>()) where expense.categoryId == id {
                expense.categoryId = nil
            }
        }
    }

    // New Month: ModelContext+NewMonth.swift

    // MARK: Savings Boost

    /// Turning boost on is ignored when the boosted rate would exceed available income.
    func setSavingsBoostEnabled(_ enabled: Bool) throws {
        try applySavingsBoost(enabled)
        try commit()
    }

    // MARK: Settings

    /// Creates the allocation if none is stored yet, so edits are never silently dropped.
    /// A nil `payday` leaves the stored one unchanged.
    func saveSettings(
        name: String,
        currencyCode: String,
        remainingMoneyDestination: RemainingMoneyDestination,
        savingsAllocation entry: SavingsAllocationEntry,
        payday: PaydaySettings? = nil
    ) throws {
        try allOrNothing {
            let accounts = try fetch(FetchDescriptor<Account>()).map { $0.toEntry() }

            if let profile = try first(UserProfile.self) {
                profile.name = name
                profile.currencyCode = currencyCode
                profile.remainingMoneyDestination = accounts.resolvedRemainingDestination(remainingMoneyDestination)
                if let payday {
                    profile.payday = payday
                }
            }

            let safeEntry = entry.withSafeBoost
            if let allocation = try first(SavingsAllocation.self) {
                allocation.update(from: safeEntry)
            } else {
                insert(SavingsAllocation(from: safeEntry))
            }
        }
    }

    /// Keeps `sortOrder` and `isPrimary`; the primary account's type can't change, and a unique
    /// type already held by another account is rejected. Only one account can be primary
    /// savings, so marking this one clears the flag on the others.
    func updateAccount(_ entry: AccountEntry) throws {
        let id = entry.id
        guard let account = try first(Account.self, where: #Predicate { $0.id == id }) else {
            throw PersistenceError.notFound(id)
        }
        var entry = entry
        if account.isPrimary {
            entry.accountType = .primary
            entry.isPrimarySavings = false
        } else {
            let accounts = try fetch(FetchDescriptor<Account>()).map { $0.toEntry() }
            guard accounts.canAssign(entry.accountType, toAccount: id) else {
                throw PersistenceError.accountTypeNotAllowed(entry.accountType)
            }
        }
        try allOrNothing {
            account.name = entry.name
            account.purpose = entry.purpose
            account.accountType = entry.accountType
            account.isPrimarySavings = entry.isPrimarySavings
            account.emergencyMultiplier = entry.emergencyMultiplier
            account.emergencyHardCap = entry.emergencyHardCap
            account.currentBalance = entry.currentBalance

            if entry.isPrimarySavings {
                for other in try fetch(FetchDescriptor<Account>()) where other.id != id {
                    other.isPrimarySavings = false
                }
            }
        }
    }
}

// MARK: - Helpers

extension ModelContext {
    func applySavingsBoost(_ enabled: Bool) throws {
        guard let allocation = try first(SavingsAllocation.self) else { return }
        var entry = allocation.toEntry()
        entry.boostEnabled = enabled
        allocation.update(from: entry.withSafeBoost)
    }

    func commit() throws {
        do {
            try save()
        } catch {
            rollback()
            throw error
        }
    }

    /// Makes `changes` and saves them once. A failure anywhere, not only in the save, rolls back:
    /// changes left pending (e.g. half the deletions of a restore) would otherwise be written by
    /// the next unrelated save.
    func allOrNothing(_ changes: () throws -> Void) throws {
        do {
            try changes()
            try save()
        } catch {
            rollback()
            throw error
        }
    }

    func first<T: PersistentModel>(_ type: T.Type, where predicate: Predicate<T>? = nil) throws -> T? {
        var descriptor = FetchDescriptor<T>(predicate: predicate)
        descriptor.fetchLimit = 1
        return try fetch(descriptor).first
    }

    func existingExpense(id: UUID) throws -> Expense {
        guard let expense = try first(Expense.self, where: #Predicate { $0.id == id }) else {
            throw PersistenceError.notFound(id)
        }
        return expense
    }

    func deleteAllModels() throws {
        for model in PersistenceSchema.models {
            try deleteAll(model)
        }
    }

    /// Deletes one by one: `delete(model:)` is a batch delete that `rollback()` doesn't undo, so
    /// a failed save after it would leave the store empty.
    func deleteAll<T: PersistentModel>(_ model: T.Type) throws {
        for object in try fetch(FetchDescriptor<T>()) {
            delete(object)
        }
    }
}
