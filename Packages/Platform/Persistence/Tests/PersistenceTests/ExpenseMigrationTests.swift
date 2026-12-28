import Foundation
import SwiftData
import Testing
@testable import Persistence

/// Stores exist with an `Expense.dueMonth` column. They must open and keep the rest of each expense.
@MainActor
struct ExpenseMigrationTests {

    /// `Expense` as stored with a due month. Same class name, so same entity.
    @Model
    final class Expense {
        @Attribute(.unique) var id: UUID
        var name: String
        var amount: Decimal
        var frequencyRaw: String
        var icon: String
        var isEnabled: Bool
        var linkedAccountId: UUID?
        var categoryId: UUID?
        var notes: String?
        var createdAt: Date
        var sortOrder: Int
        var dueMonth: Int?

        init(id: UUID, name: String, amount: Decimal) {
            self.id = id
            self.name = name
            self.amount = amount
            self.frequencyRaw = "annual"
            self.icon = "car.fill"
            self.isEnabled = true
            self.createdAt = Date()
            self.sortOrder = 0
            self.linkedAccountId = id
            self.notes = "Yearly"
            self.dueMonth = 3
        }
    }

    @Test func aStoreWithDueMonthsKeepsEveryExpense() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let storeURL = directory.appending(path: "Diameris.store")
        let id = UUID()

        do {
            let old = try ModelContainer(
                for: Schema([Expense.self]),
                configurations: ModelConfiguration(url: storeURL)
            )
            old.mainContext.insert(Expense(id: id, name: "RCA", amount: 1200))
            try old.mainContext.save()
        }

        let current = try ModelContainer(
            for: Schema(PersistenceSchema.models),
            configurations: ModelConfiguration(url: storeURL)
        )
        let expenses = try current.mainContext.all(Persistence.Expense.self)

        let migrated = try #require(expenses.first)
        #expect(expenses.count == 1)
        #expect(migrated.id == id)
        #expect(migrated.name == "RCA")
        #expect(migrated.amount == 1200)
        #expect(migrated.frequency == .annual)
        #expect(migrated.linkedAccountId == id)
        #expect(migrated.notes == "Yearly")
        #expect(migrated.isEnabled)
    }
}
