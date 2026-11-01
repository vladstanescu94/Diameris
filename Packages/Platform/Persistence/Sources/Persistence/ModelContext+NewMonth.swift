import Foundation
import SwiftData
import Domain

public enum NewMonthError: Error, Equatable {
    /// A month's plan needs an income; nothing was saved.
    case missingIncome
}

// MARK: - New Month

public extension ModelContext {

    /// Saves a New Month run in one save: the income, every account's balance after the
    /// transfers, the boost choice, and the month's `MonthlyRecord`. A record already stored for
    /// the same calendar month is replaced in place, so a re-run never leaves two.
    ///
    /// Accounts without a snapshot in `record` keep their balance. If anything fails, every
    /// change made here is rolled back and the error rethrown.
    func applyNewMonth(
        _ record: MonthlyPlanRecord,
        savingsBoostEnabled: Bool? = nil,
        calendar: Calendar = .current
    ) throws {
        do {
            if let storedIncome = try first(Income.self) {
                storedIncome.amount = record.income
            }
            let balances = record.balancesAfter
            for account in try fetch(FetchDescriptor<Account>()) {
                if let balance = balances[account.id] {
                    account.currentBalance = balance
                }
            }
            if let savingsBoostEnabled {
                try applySavingsBoost(savingsBoostEnabled)
            }
            try upsertMonthlyRecord(record, calendar: calendar)
            try save()
        } catch {
            rollback()
            throw error
        }
    }

    /// Every stored month, newest first.
    func monthlyHistory() throws -> MonthlyHistory {
        MonthlyHistory(try fetch(FetchDescriptor<MonthlyRecord>()).map { $0.toEntry() })
    }
}

// MARK: - Helpers

extension ModelContext {
    fileprivate func upsertMonthlyRecord(_ entry: MonthlyPlanRecord, calendar: Calendar) throws {
        guard entry.income > 0 else { throw NewMonthError.missingIncome }

        var normalized = entry
        normalized.month = MonthlyHistory.monthStart(of: entry.month, calendar: calendar)
        guard let interval = calendar.dateInterval(of: .month, for: normalized.month) else {
            insert(MonthlyRecord(from: normalized))
            return
        }
        let start = interval.start
        let end = interval.end
        let sameMonth = try fetch(FetchDescriptor<MonthlyRecord>(
            predicate: #Predicate { $0.month >= start && $0.month < end },
            sortBy: [SortDescriptor(\.createdAt)]
        ))

        guard let existing = sameMonth.first else {
            insert(MonthlyRecord(from: normalized))
            return
        }
        existing.replacePlan(with: normalized)
        for duplicate in sameMonth.dropFirst() {
            delete(duplicate)
        }
    }
}
