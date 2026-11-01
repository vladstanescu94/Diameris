import Foundation
import SwiftData
import Testing
@testable import Persistence

/// Export → wipe → restore against a fresh in-memory store per test.
@MainActor
struct ModelContextBackupTests {
    let container: ModelContainer
    var context: ModelContext { container.mainContext }

    init() throws {
        container = try makeInMemoryContainer()
    }

    private struct Ids {
        let joint: UUID
        let pets: UUID
    }

    /// Every model type with every stored property set to a non-default value (so a property
    /// the backup drops can't round-trip by luck), and links between them.
    @discardableResult
    private func seedEverything() throws -> Ids {
        let joint = Account(
            name: "Joint", purpose: "Groceries", sortOrder: 1, accountType: .joint, currentBalance: 150.25
        )
        joint.isPrimarySavings = true
        let pets = CustomCategory(name: "Pets", icon: "pawprint.fill", colorHex: "#FF9500", sortOrder: 101)
        let profile = UserProfile(name: "Ana", currencyCode: "EUR", remainingMoneyDestination: .personal)
        profile.payday = PaydaySettings(workingDay: 7, reminderEnabled: true)
        context.insert(profile)
        let income = Income(name: "Salary", amount: 8_500.55, frequency: .annual)
        income.isActive = false
        context.insert(income)
        context.insert(Account(name: "ING", isPrimary: true, accountType: .primary, currentBalance: 1_000))
        context.insert(joint)
        context.insert(Account(
            name: "Rainy day", sortOrder: 2, accountType: .emergency,
            emergencyMultiplier: 4.5, emergencyHardCap: 30_000, currentBalance: 12_000.01
        ))
        context.insert(pets)
        context.insert(Expense(
            name: "Vet", amount: 1_200.33, icon: "cross.case.fill", frequency: .annual,
            linkedAccountId: joint.id, categoryId: pets.id, notes: "Twice a year", isEnabled: false, sortOrder: 4,
            dueMonth: 9
        ))
        context.insert(Expense(name: "Rent", amount: 1_500, icon: "house.fill"))
        context.insert(SavingsAllocation(
            percentage: 0.27, boostEnabled: true, boostMultiplier: 2, allocationMode: .split,
            savingsInputMode: .fixedAmount, fixedAmount: 321.5,
            splitEmergencyInputMode: .percentage, splitEmergencyAmount: 450.5, splitEmergencyPercentage: 0.11,
            splitSavingsInputMode: .percentage, splitSavingsAmount: 99.9, splitSavingsPercentage: 0.16
        ))
        let record = MonthlyRecord(
            month: .now, incomeAmount: 8_500.55, totalExpenses: 4_000, totalSavings: 2_000,
            remainingMoney: 2_500.55, transfersExecuted: true,
            accountSnapshots: [AccountSnapshot(
                accountId: joint.id, accountName: "Joint", accountType: "joint",
                balanceBefore: 10, transferAmount: 600, balanceAfter: 610
            )]
        )
        record.updatedAt = .now.addingTimeInterval(3_600)
        record.remainingDestinationRaw = RemainingMoneyDestination.personal.rawValue
        context.insert(record)
        try context.save()
        return Ids(joint: joint.id, pets: pets.id)
    }

    // MARK: - Every stored property is backed up

    /// The stored properties that `makeBackup`, `restore(from:)` and `seedEverything` cover.
    private static let backedUpProperties: [String: Set<String>] = [
        "UserProfile": [
            "name", "currencyCode", "createdAt", "remainingMoneyDestinationRaw", "paydayWorkingDay", "paydayReminderEnabled"
        ],
        "Income": ["id", "name", "amount", "frequencyRaw", "isActive", "createdAt"],
        "Expense": [
            "id", "name", "amount", "frequencyRaw", "icon", "isEnabled", "linkedAccountId", "categoryId", "notes",
            "createdAt", "sortOrder", "dueMonth"
        ],
        "Account": [
            "id", "name", "purpose", "isPrimary", "sortOrder", "accountTypeRaw", "isPrimarySavings",
            "emergencyMultiplier", "emergencyHardCap", "currentBalance", "createdAt"
        ],
        "SavingsAllocation": [
            "id", "percentage", "boostEnabled", "boostMultiplier", "createdAt", "allocationModeRaw",
            "savingsInputModeRaw", "fixedAmount", "splitEmergencyInputModeRaw", "splitEmergencyAmount",
            "splitEmergencyPercentage", "splitSavingsInputModeRaw", "splitSavingsAmount", "splitSavingsPercentage"
        ],
        "MonthlyRecord": [
            "id", "month", "incomeAmount", "totalExpenses", "totalSavings", "remainingMoney", "transfersExecuted",
            "createdAt", "updatedAt", "remainingDestinationRaw", "accountSnapshotsData"
        ],
        "CustomCategory": ["id", "name", "icon", "colorHex", "sortOrder", "createdAt"]
    ]

    /// Fails when a stored property is added (or removed) without updating the backup, which
    /// would otherwise silently lose that property on every restore.
    @Test func `Every stored property of every model is covered by the backup`() {
        let schema = Schema(PersistenceSchema.models)
        let stored = Dictionary(uniqueKeysWithValues: schema.entities.map { entity in
            (entity.name, Set(entity.storedProperties.map(\.name)))
        })

        #expect(Set(stored.keys) == Set(Self.backedUpProperties.keys), "A model was added: back it up and list it here")
        for (entity, properties) in stored {
            let covered = Self.backedUpProperties[entity] ?? []
            let added = properties.subtracting(covered).sorted()
            let removed = covered.subtracting(properties).sorted()
            #expect(
                properties == covered,
                "\(entity): new \(added), gone \(removed). Add a new property to DiamerisBackup, makeBackup, restore(from:) and seedEverything (non-default value), then list it here."
            )
        }
    }

    @Test func `Fields added after the first backup format survive a restore through JSON`() throws {
        try seedEverything()
        let backup = try context.makeBackup()
        try context.deleteAllData()

        try context.restore(from: try DiamerisBackup.decodeJSON(try backup.encodedJSON()))

        let profile = try #require(try context.all(UserProfile.self).first)
        #expect(profile.paydayWorkingDay == 7)
        #expect(profile.paydayReminderEnabled)
        #expect(try context.all(Expense.self).first { $0.name == "Vet" }?.dueMonth == 9)
        let record = try #require(try context.all(MonthlyRecord.self).first)
        #expect(record.updatedAt != nil)
        #expect(record.toEntry().remainingDestination == .personal)
    }

    // MARK: - Round trip

    @Test func `Export, wipe and restore gives back identical data`() throws {
        try seedEverything()
        let before = try context.makeBackup(exportedAt: .now)

        try context.deleteAllData()
        try context.restore(from: before)

        #expect(try context.makeBackup(exportedAt: before.exportedAt) == before)
    }

    @Test func `Restoring a backup over the same data keeps every row exactly once`() throws {
        try seedEverything()
        let backup = try context.makeBackup()

        try context.restore(from: backup)

        #expect(try context.makeBackup(exportedAt: backup.exportedAt) == backup)
        #expect(try context.all(Account.self).count == 3)
        #expect(try context.all(Expense.self).count == 2)
        #expect(try context.all(UserProfile.self).count == 1)
    }

    @Test func `Expense links to accounts and categories survive a restore`() throws {
        let ids = try seedEverything()
        let backup = try context.makeBackup()
        try context.deleteAllData()

        try context.restore(from: backup)

        let vet = try #require(try context.all(Expense.self).first { $0.name == "Vet" })
        #expect(vet.linkedAccountId == ids.joint)
        #expect(vet.categoryId == ids.pets)
        #expect(try context.all(Account.self).contains { $0.id == ids.joint })
        #expect(try context.all(CustomCategory.self).contains { $0.id == ids.pets })
    }

    @Test func `A restore survives the JSON file round trip`() throws {
        try seedEverything()
        let backup = try context.makeBackup()
        let decoded = try DiamerisBackup.decodeJSON(try backup.encodedJSON())
        try context.deleteAllData()

        try context.restore(from: decoded)

        let restored = try context.makeBackup(exportedAt: backup.exportedAt)
        #expect(restored.accounts.map(\.currentBalance) == backup.accounts.map(\.currentBalance))
        #expect(restored.expenses.map(\.amount) == backup.expenses.map(\.amount))
        #expect(restored.savingsAllocation?.toEntry().splitEmergencyAmount == 450.5)
        #expect(restored.monthlyRecords.first?.accountSnapshots.first?.balanceAfter == 610)
    }

    @Test func `A restore saves, so the app's change observer refreshes the UI`() async throws {
        try seedEverything()
        let backup = try context.makeBackup()

        try await confirmation { saved in
            let observer = NotificationCenter.default.addObserver(
                forName: ModelContext.didSave, object: context, queue: nil
            ) { _ in saved() }
            defer { NotificationCenter.default.removeObserver(observer) }

            try context.restore(from: backup)
        }
    }

    // MARK: - Failure leaves the store untouched

    @Test func `A restore that fails before saving leaves the existing data untouched`() throws {
        try seedEverything()
        let before = try context.makeBackup()
        var replacement = before
        replacement.profile?.name = "Someone else"
        replacement.accounts.removeAll()
        replacement.expenses.removeAll()

        struct SimulatedSaveFailure: Error {}
        #expect(throws: SimulatedSaveFailure.self) {
            try context.restore(from: replacement, afterDeleting: {}) { throw SimulatedSaveFailure() }
        }

        let after = try context.makeBackup(exportedAt: before.exportedAt)
        #expect(after.profile == before.profile)
        #expect(after.accounts == before.accounts)
        #expect(after.expenses == before.expenses)
        #expect(after.incomes == before.incomes)
        #expect(after.customCategories == before.customCategories)
        #expect(after.savingsAllocation == before.savingsAllocation)
        #expect(after.monthlyRecords == before.monthlyRecords)
        #expect(context.hasChanges == false)
    }

    @Test func `A restore that fails while deleting leaves nothing for a later save to write`() throws {
        try seedEverything()
        let before = try context.makeBackup()

        struct SimulatedDeleteFailure: Error {}
        #expect(throws: SimulatedDeleteFailure.self) {
            try context.restore(from: before, afterDeleting: { throw SimulatedDeleteFailure() }, beforeCommit: {})
        }
        #expect(context.hasChanges == false)

        try context.insertCustomCategory(id: UUID(), name: "Gifts", icon: "gift.fill", colorHex: "#FF2D55")

        let after = try context.makeBackup(exportedAt: before.exportedAt)
        #expect(after.profile == before.profile)
        #expect(after.accounts == before.accounts)
        #expect(after.expenses == before.expenses)
        #expect(after.incomes == before.incomes)
        #expect(after.savingsAllocation == before.savingsAllocation)
        #expect(after.monthlyRecords == before.monthlyRecords)
        #expect(after.customCategories.count == before.customCategories.count + 1)
    }

    @Test func `An invalid backup is refused before anything is deleted`() throws {
        try seedEverything()
        let before = try context.makeBackup()
        var invalid = before
        invalid.profile = nil

        #expect(throws: BackupError.missingProfile) {
            try context.restore(from: invalid)
        }

        #expect(try context.makeBackup(exportedAt: before.exportedAt) == before)
    }

    // MARK: - Export details

    @Test func `An empty store exports a backup without a profile`() throws {
        let backup = try context.makeBackup()
        #expect(backup.profile == nil)
        #expect(backup.accounts.isEmpty)
        #expect(backup.formatVersion == DiamerisBackup.currentFormatVersion)
    }

    @Test func `Accounts and expenses are exported in their display order`() throws {
        try seedEverything()
        let backup = try context.makeBackup()
        #expect(backup.accounts.map(\.name) == ["ING", "Joint", "Rainy day"])
        #expect(backup.expenses.map(\.name) == ["Rent", "Vet"])
    }
}
