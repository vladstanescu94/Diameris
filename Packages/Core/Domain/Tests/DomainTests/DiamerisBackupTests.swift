import Foundation
import Testing
@testable import Domain

struct DiamerisBackupTests {

    // Whole seconds: the file stores dates as ISO 8601 without fractions.
    static let exportedAt = Date(timeIntervalSince1970: 1_793_000_000)
    static let joint = UUID()
    static let pets = UUID()

    static let sample = DiamerisBackup(
        exportedAt: exportedAt,
        appVersion: "1.0 (7)",
        profile: .init(
            name: "Ana", currencyCode: "RON", remainingMoneyDestination: "personal", createdAt: exportedAt,
            paydayWorkingDay: 7, paydayReminderEnabled: true
        ),
        incomes: [.init(id: UUID(), name: "Salary", amount: 8_500.55, frequency: "monthly", createdAt: exportedAt)],
        accounts: [
            .init(id: UUID(), name: "ING", accountType: "primary", isPrimary: true, currentBalance: 1_234.56),
            .init(id: joint, name: "Joint", purpose: "Groceries", accountType: "joint", currentBalance: 0.1, sortOrder: 1),
            .init(
                id: UUID(), name: "Rainy day", accountType: "emergency",
                emergencyMultiplier: 4.5, emergencyHardCap: 30_000.99, currentBalance: 12_000, sortOrder: 2
            )
        ],
        expenses: [
            .init(
                id: UUID(), name: "Insurance", amount: 1_200.33, frequency: "annual", icon: "car.fill",
                isEnabled: false, linkedAccountId: joint, categoryId: pets, notes: "Due in March", sortOrder: 3,
                dueMonth: 3
            )
        ],
        customCategories: [.init(id: pets, name: "Pets", icon: "pawprint.fill", colorHex: "#FF9500", sortOrder: 101)],
        savingsAllocation: .init(from: SavingsAllocationEntry(
            percentage: 0.27, boostEnabled: true, allocationMode: .split,
            splitEmergencyAmount: 450.5, splitSavingsPercentage: 0.12
        )),
        monthlyRecords: [
            .init(
                id: UUID(), month: exportedAt, incomeAmount: 8_500.55, totalExpenses: 4_000.01,
                totalSavings: 2_000, remainingMoney: 2_500.54, transfersExecuted: true, createdAt: exportedAt,
                updatedAt: exportedAt.addingTimeInterval(86_400), remainingDestination: "personal",
                accountSnapshots: [.init(
                    accountId: joint, accountName: "Joint", accountType: "joint",
                    balanceBefore: 10.01, transferAmount: 600.02, balanceAfter: 610.03
                )]
            )
        ]
    )

    // MARK: - Round trip

    @Test func `A backup survives a JSON round trip unchanged, cents included`() throws {
        let data = try Self.sample.encodedJSON()
        let decoded = try DiamerisBackup.decodeJSON(data)
        #expect(decoded == Self.sample)
    }

    @Test func `The file is pretty-printed with ISO 8601 dates`() throws {
        let text = String(decoding: try Self.sample.encodedJSON(), as: UTF8.self)
        #expect(text.contains("\n  \"accounts\""))
        #expect(text.contains("\"exportedAt\" : \"2026-10-26T"))
    }

    // MARK: - Tolerant decoding

    @Test func `A minimal file from an older build imports with defaults`() throws {
        let json = """
        {
          "formatVersion": 1,
          "exportedAt": "2026-11-01T10:00:00Z",
          "profile": { "currencyCode": "EUR" },
          "accounts": [ { "id": "6F1D2C1E-0000-4000-8000-000000000001", "name": "Main", "accountType": "primary" } ],
          "expenses": [ { "id": "6F1D2C1E-0000-4000-8000-000000000002", "name": "Rent", "amount": 1500 } ],
          "savingsAllocation": { "percentage": 0.3 }
        }
        """
        let backup = try DiamerisBackup.decodeJSON(Data(json.utf8))

        #expect(backup.profile?.remainingMoneyDestination == "primarySavings")
        #expect(backup.incomes.isEmpty)
        #expect(backup.monthlyRecords.isEmpty)
        let expense = try #require(backup.expenses.first)
        #expect(expense.frequency == "monthly")
        #expect(expense.isEnabled)
        #expect(expense.linkedAccountId == nil)
        #expect(expense.dueMonth == nil)
        #expect(backup.profile?.paydayWorkingDay == nil)
        #expect(backup.profile?.paydayReminderEnabled == false)
        let allocation = try #require(backup.savingsAllocation).toEntry()
        #expect(allocation.percentage == 0.3)
        #expect(allocation.allocationMode == .prioritized)
        #expect(allocation.splitEmergencyPercentage == SavingsAllocationEntry().splitEmergencyPercentage)
    }

    @Test func `A record from an older build has no update date or destination`() throws {
        let json = """
        {
          "formatVersion": 1,
          "exportedAt": "2026-11-01T10:00:00Z",
          "profile": { "currencyCode": "RON" },
          "monthlyRecords": [ { "id": "6F1D2C1E-0000-4000-8000-000000000003", "month": "2026-10-01T00:00:00Z" } ]
        }
        """
        let record = try #require(try DiamerisBackup.decodeJSON(Data(json.utf8)).monthlyRecords.first)
        #expect(record.updatedAt == nil)
        #expect(record.remainingDestination == nil)
    }

    @Test func `A file from a newer build with extra fields still imports`() throws {
        let json = """
        {
          "formatVersion": 1,
          "exportedAt": "2026-11-01T10:00:00.250Z",
          "somethingNew": { "nested": true },
          "profile": { "name": "Ana", "currencyCode": "RON", "paydayWorkingDay": 3, "somethingElse": 1 },
          "expenses": [ { "id": "6F1D2C1E-0000-4000-8000-000000000002", "name": "Tax", "amount": 900,
                          "frequency": "annual", "dueMonth": 5, "future": "x" } ]
        }
        """
        let backup = try DiamerisBackup.decodeJSON(Data(json.utf8))
        #expect(backup.profile?.name == "Ana")
        #expect(backup.profile?.paydayWorkingDay == 3)
        #expect(backup.expenses.map(\.frequency) == ["annual"])
        #expect(backup.expenses.map(\.dueMonth) == [5])
    }

    @Test func `Unknown enum raw values fall back instead of failing the import`() throws {
        var allocation = try #require(Self.sample.savingsAllocation)
        allocation.allocationMode = "somethingFuture"
        allocation.splitSavingsInputMode = "somethingFuture"
        #expect(allocation.toEntry().allocationMode == .prioritized)
        #expect(allocation.toEntry().splitSavingsInputMode == .fixedAmount)
    }

    // MARK: - Validation

    @Test func `A file from a newer, incompatible format is refused`() throws {
        var backup = Self.sample
        backup.formatVersion = DiamerisBackup.currentFormatVersion + 1
        let data = try backup.encodedJSON()
        #expect(throws: BackupError.unsupportedFormatVersion(DiamerisBackup.currentFormatVersion + 1)) {
            try DiamerisBackup.decodeJSON(data)
        }
    }

    @Test func `A backup without a profile is refused, since restoring it would wipe the app`() throws {
        var backup = Self.sample
        backup.profile = nil
        #expect(throws: BackupError.missingProfile) { try backup.validate() }
    }

    @Test func `Duplicate ids are refused, since the store would silently merge them`() throws {
        var backup = Self.sample
        backup.accounts.append(backup.accounts[0])
        #expect(throws: BackupError.duplicateIds) { try backup.validate() }
    }

    @Test(arguments: [
        "",
        "{}",
        "[1, 2, 3]",
        #"{ "formatVersion": 1, "exportedAt": "yesterday", "profile": { "currencyCode": "RON" } }"#
    ])
    func `Files that aren't Diameris backups are rejected`(json: String) {
        #expect(throws: DecodingError.self) { try DiamerisBackup.decodeJSON(Data(json.utf8)) }
    }
}
