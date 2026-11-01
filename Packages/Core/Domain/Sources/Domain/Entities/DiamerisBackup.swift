import Foundation

/// A full copy of the user's data, written as JSON by export and by the automatic backup.
///
/// Versioning rule: adding a field never bumps `formatVersion`. A new field is optional (or
/// decodes with a default) so older files still import, and unknown keys are ignored so files
/// written by a newer build stay readable. Bump `formatVersion` only when older builds would
/// read a file *wrongly* (a field renamed or given a new meaning); they then refuse it.
///
/// Enum-backed fields are stored as their raw strings, so a value added by a newer build falls
/// back the same way the stored models do instead of failing the whole import.
public struct DiamerisBackup: Codable, Sendable, Equatable {
    public static let currentFormatVersion = 1

    public var formatVersion: Int
    public var exportedAt: Date
    public var appVersion: String?
    public var profile: Profile?
    public var incomes: [Income]
    public var accounts: [Account]
    public var expenses: [Expense]
    public var customCategories: [CustomCategory]
    public var savingsAllocation: SavingsAllocation?
    public var monthlyRecords: [MonthlyRecord]

    public init(
        formatVersion: Int = DiamerisBackup.currentFormatVersion,
        exportedAt: Date,
        appVersion: String? = nil,
        profile: Profile?,
        incomes: [Income] = [],
        accounts: [Account] = [],
        expenses: [Expense] = [],
        customCategories: [CustomCategory] = [],
        savingsAllocation: SavingsAllocation? = nil,
        monthlyRecords: [MonthlyRecord] = []
    ) {
        self.formatVersion = formatVersion
        self.exportedAt = exportedAt
        self.appVersion = appVersion
        self.profile = profile
        self.incomes = incomes
        self.accounts = accounts
        self.expenses = expenses
        self.customCategories = customCategories
        self.savingsAllocation = savingsAllocation
        self.monthlyRecords = monthlyRecords
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        formatVersion = try container.decode(Int.self, forKey: .formatVersion)
        exportedAt = try container.decode(Date.self, forKey: .exportedAt)
        appVersion = try container.decodeIfPresent(String.self, forKey: .appVersion)
        profile = try container.decodeIfPresent(Profile.self, forKey: .profile)
        incomes = try container.decode([Income].self, forKey: .incomes, default: [])
        accounts = try container.decode([Account].self, forKey: .accounts, default: [])
        expenses = try container.decode([Expense].self, forKey: .expenses, default: [])
        customCategories = try container.decode([CustomCategory].self, forKey: .customCategories, default: [])
        savingsAllocation = try container.decodeIfPresent(SavingsAllocation.self, forKey: .savingsAllocation)
        monthlyRecords = try container.decode([MonthlyRecord].self, forKey: .monthlyRecords, default: [])
    }
}

// MARK: - Records

extension DiamerisBackup {
    public struct Profile: Codable, Sendable, Equatable {
        public var name: String
        public var currencyCode: String
        public var remainingMoneyDestination: String
        public var createdAt: Date?
        /// Payday as the Nth working day of the month (1–10); nil when not set.
        public var paydayWorkingDay: Int?
        public var paydayReminderEnabled: Bool

        public init(
            name: String,
            currencyCode: String,
            remainingMoneyDestination: String,
            createdAt: Date? = nil,
            paydayWorkingDay: Int? = nil,
            paydayReminderEnabled: Bool = false
        ) {
            self.name = name
            self.currencyCode = currencyCode
            self.remainingMoneyDestination = remainingMoneyDestination
            self.createdAt = createdAt
            self.paydayWorkingDay = paydayWorkingDay
            self.paydayReminderEnabled = paydayReminderEnabled
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            name = try container.decode(String.self, forKey: .name, default: "")
            currencyCode = try container.decode(String.self, forKey: .currencyCode)
            remainingMoneyDestination = try container.decode(
                String.self, forKey: .remainingMoneyDestination,
                default: RemainingMoneyDestination.primarySavings.rawValue
            )
            createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt)
            paydayWorkingDay = try container.decodeIfPresent(Int.self, forKey: .paydayWorkingDay)
            paydayReminderEnabled = try container.decode(Bool.self, forKey: .paydayReminderEnabled, default: false)
        }
    }

    public struct Income: Codable, Sendable, Equatable {
        public var id: UUID
        public var name: String
        public var amount: Decimal
        public var frequency: String
        public var isActive: Bool
        public var createdAt: Date?

        public init(id: UUID, name: String, amount: Decimal, frequency: String, isActive: Bool = true, createdAt: Date? = nil) {
            self.id = id
            self.name = name
            self.amount = amount
            self.frequency = frequency
            self.isActive = isActive
            self.createdAt = createdAt
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            id = try container.decode(UUID.self, forKey: .id)
            name = try container.decode(String.self, forKey: .name, default: "")
            amount = try container.decode(Decimal.self, forKey: .amount)
            frequency = try container.decode(String.self, forKey: .frequency, default: Frequency.monthly.rawValue)
            isActive = try container.decode(Bool.self, forKey: .isActive, default: true)
            createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt)
        }
    }

    public struct Account: Codable, Sendable, Equatable {
        public var id: UUID
        public var name: String
        public var purpose: String?
        public var accountType: String
        public var isPrimary: Bool
        public var isPrimarySavings: Bool
        public var emergencyMultiplier: Double?
        public var emergencyHardCap: Decimal?
        public var currentBalance: Decimal
        public var sortOrder: Int
        public var createdAt: Date?

        public init(
            id: UUID,
            name: String,
            purpose: String? = nil,
            accountType: String,
            isPrimary: Bool = false,
            isPrimarySavings: Bool = false,
            emergencyMultiplier: Double? = nil,
            emergencyHardCap: Decimal? = nil,
            currentBalance: Decimal = 0,
            sortOrder: Int = 0,
            createdAt: Date? = nil
        ) {
            self.id = id
            self.name = name
            self.purpose = purpose
            self.accountType = accountType
            self.isPrimary = isPrimary
            self.isPrimarySavings = isPrimarySavings
            self.emergencyMultiplier = emergencyMultiplier
            self.emergencyHardCap = emergencyHardCap
            self.currentBalance = currentBalance
            self.sortOrder = sortOrder
            self.createdAt = createdAt
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            id = try container.decode(UUID.self, forKey: .id)
            name = try container.decode(String.self, forKey: .name, default: "")
            purpose = try container.decodeIfPresent(String.self, forKey: .purpose)
            accountType = try container.decode(String.self, forKey: .accountType, default: AccountType.other.rawValue)
            isPrimary = try container.decode(Bool.self, forKey: .isPrimary, default: false)
            isPrimarySavings = try container.decode(Bool.self, forKey: .isPrimarySavings, default: false)
            emergencyMultiplier = try container.decodeIfPresent(Double.self, forKey: .emergencyMultiplier)
            emergencyHardCap = try container.decodeIfPresent(Decimal.self, forKey: .emergencyHardCap)
            currentBalance = try container.decode(Decimal.self, forKey: .currentBalance, default: 0)
            sortOrder = try container.decode(Int.self, forKey: .sortOrder, default: 0)
            createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt)
        }
    }

    public struct Expense: Codable, Sendable, Equatable {
        public var id: UUID
        public var name: String
        public var amount: Decimal
        public var frequency: String
        public var icon: String
        public var isEnabled: Bool
        /// nil means the Primary account.
        public var linkedAccountId: UUID?
        public var categoryId: UUID?
        public var notes: String?
        public var sortOrder: Int
        public var createdAt: Date?
        /// 1–12 for annual expenses; nil when unknown.
        public var dueMonth: Int?

        public init(
            id: UUID,
            name: String,
            amount: Decimal,
            frequency: String,
            icon: String,
            isEnabled: Bool = true,
            linkedAccountId: UUID? = nil,
            categoryId: UUID? = nil,
            notes: String? = nil,
            sortOrder: Int = 0,
            createdAt: Date? = nil,
            dueMonth: Int? = nil
        ) {
            self.id = id
            self.name = name
            self.amount = amount
            self.frequency = frequency
            self.icon = icon
            self.isEnabled = isEnabled
            self.linkedAccountId = linkedAccountId
            self.categoryId = categoryId
            self.notes = notes
            self.sortOrder = sortOrder
            self.createdAt = createdAt
            self.dueMonth = dueMonth
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            id = try container.decode(UUID.self, forKey: .id)
            name = try container.decode(String.self, forKey: .name, default: "")
            amount = try container.decode(Decimal.self, forKey: .amount)
            frequency = try container.decode(String.self, forKey: .frequency, default: Frequency.monthly.rawValue)
            icon = try container.decode(String.self, forKey: .icon, default: "circle")
            isEnabled = try container.decode(Bool.self, forKey: .isEnabled, default: true)
            linkedAccountId = try container.decodeIfPresent(UUID.self, forKey: .linkedAccountId)
            categoryId = try container.decodeIfPresent(UUID.self, forKey: .categoryId)
            notes = try container.decodeIfPresent(String.self, forKey: .notes)
            sortOrder = try container.decode(Int.self, forKey: .sortOrder, default: 0)
            createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt)
            dueMonth = try container.decodeIfPresent(Int.self, forKey: .dueMonth)
        }
    }

    public struct CustomCategory: Codable, Sendable, Equatable {
        public var id: UUID
        public var name: String
        public var icon: String
        public var colorHex: String
        public var sortOrder: Int
        public var createdAt: Date?

        public init(id: UUID, name: String, icon: String, colorHex: String, sortOrder: Int = 100, createdAt: Date? = nil) {
            self.id = id
            self.name = name
            self.icon = icon
            self.colorHex = colorHex
            self.sortOrder = sortOrder
            self.createdAt = createdAt
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            id = try container.decode(UUID.self, forKey: .id)
            name = try container.decode(String.self, forKey: .name)
            icon = try container.decode(String.self, forKey: .icon, default: "tag.fill")
            colorHex = try container.decode(String.self, forKey: .colorHex, default: "#8E8E93")
            sortOrder = try container.decode(Int.self, forKey: .sortOrder, default: 100)
            createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt)
        }
    }

    /// Defaults match `SavingsAllocationEntry`'s.
    public struct SavingsAllocation: Codable, Sendable, Equatable {
        public var id: UUID
        public var percentage: Double
        public var boostEnabled: Bool
        public var boostMultiplier: Double
        public var allocationMode: String
        public var savingsInputMode: String
        public var fixedAmount: Decimal
        public var splitEmergencyInputMode: String
        public var splitEmergencyAmount: Decimal
        public var splitEmergencyPercentage: Double
        public var splitSavingsInputMode: String
        public var splitSavingsAmount: Decimal
        public var splitSavingsPercentage: Double
        public var createdAt: Date?

        public init(from entry: SavingsAllocationEntry, createdAt: Date? = nil) {
            id = entry.id
            percentage = entry.percentage
            boostEnabled = entry.boostEnabled
            boostMultiplier = entry.boostMultiplier
            allocationMode = entry.allocationMode.rawValue
            savingsInputMode = entry.savingsInputMode.rawValue
            fixedAmount = entry.fixedAmount
            splitEmergencyInputMode = entry.splitEmergencyInputMode.rawValue
            splitEmergencyAmount = entry.splitEmergencyAmount
            splitEmergencyPercentage = entry.splitEmergencyPercentage
            splitSavingsInputMode = entry.splitSavingsInputMode.rawValue
            splitSavingsAmount = entry.splitSavingsAmount
            splitSavingsPercentage = entry.splitSavingsPercentage
            self.createdAt = createdAt
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            let defaults = SavingsAllocationEntry()
            id = try container.decode(UUID.self, forKey: .id, default: UUID())
            percentage = try container.decode(Double.self, forKey: .percentage, default: defaults.percentage)
            boostEnabled = try container.decode(Bool.self, forKey: .boostEnabled, default: defaults.boostEnabled)
            boostMultiplier = try container.decode(Double.self, forKey: .boostMultiplier, default: defaults.boostMultiplier)
            allocationMode = try container.decode(String.self, forKey: .allocationMode, default: defaults.allocationMode.rawValue)
            savingsInputMode = try container.decode(String.self, forKey: .savingsInputMode, default: defaults.savingsInputMode.rawValue)
            fixedAmount = try container.decode(Decimal.self, forKey: .fixedAmount, default: defaults.fixedAmount)
            splitEmergencyInputMode = try container.decode(
                String.self, forKey: .splitEmergencyInputMode, default: defaults.splitEmergencyInputMode.rawValue
            )
            splitEmergencyAmount = try container.decode(Decimal.self, forKey: .splitEmergencyAmount, default: defaults.splitEmergencyAmount)
            splitEmergencyPercentage = try container.decode(
                Double.self, forKey: .splitEmergencyPercentage, default: defaults.splitEmergencyPercentage
            )
            splitSavingsInputMode = try container.decode(
                String.self, forKey: .splitSavingsInputMode, default: defaults.splitSavingsInputMode.rawValue
            )
            splitSavingsAmount = try container.decode(Decimal.self, forKey: .splitSavingsAmount, default: defaults.splitSavingsAmount)
            splitSavingsPercentage = try container.decode(
                Double.self, forKey: .splitSavingsPercentage, default: defaults.splitSavingsPercentage
            )
            createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt)
        }

        /// Unknown raw values fall back like the stored model's accessors do.
        public func toEntry() -> SavingsAllocationEntry {
            SavingsAllocationEntry(
                id: id,
                percentage: percentage,
                boostEnabled: boostEnabled,
                boostMultiplier: boostMultiplier,
                allocationMode: AllocationMode(rawValue: allocationMode) ?? .prioritized,
                savingsInputMode: SavingsInputMode(rawValue: savingsInputMode) ?? .percentage,
                fixedAmount: fixedAmount,
                splitEmergencyInputMode: SavingsInputMode(rawValue: splitEmergencyInputMode) ?? .fixedAmount,
                splitEmergencyAmount: splitEmergencyAmount,
                splitEmergencyPercentage: splitEmergencyPercentage,
                splitSavingsInputMode: SavingsInputMode(rawValue: splitSavingsInputMode) ?? .fixedAmount,
                splitSavingsAmount: splitSavingsAmount,
                splitSavingsPercentage: splitSavingsPercentage
            )
        }
    }

    public struct MonthlyRecord: Codable, Sendable, Equatable {
        public var id: UUID
        public var month: Date
        public var incomeAmount: Decimal
        public var totalExpenses: Decimal
        public var totalSavings: Decimal
        public var remainingMoney: Decimal
        public var transfersExecuted: Bool
        public var createdAt: Date?
        /// Set when a re-run of the month replaced the plan.
        public var updatedAt: Date?
        /// `RemainingMoneyDestination.rawValue`; nil for records saved before it was stored.
        public var remainingDestination: String?
        public var accountSnapshots: [AccountSnapshot]

        public init(
            id: UUID,
            month: Date,
            incomeAmount: Decimal,
            totalExpenses: Decimal,
            totalSavings: Decimal,
            remainingMoney: Decimal,
            transfersExecuted: Bool = false,
            createdAt: Date? = nil,
            updatedAt: Date? = nil,
            remainingDestination: String? = nil,
            accountSnapshots: [AccountSnapshot] = []
        ) {
            self.id = id
            self.month = month
            self.incomeAmount = incomeAmount
            self.totalExpenses = totalExpenses
            self.totalSavings = totalSavings
            self.remainingMoney = remainingMoney
            self.transfersExecuted = transfersExecuted
            self.createdAt = createdAt
            self.updatedAt = updatedAt
            self.remainingDestination = remainingDestination
            self.accountSnapshots = accountSnapshots
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            id = try container.decode(UUID.self, forKey: .id)
            month = try container.decode(Date.self, forKey: .month)
            incomeAmount = try container.decode(Decimal.self, forKey: .incomeAmount, default: 0)
            totalExpenses = try container.decode(Decimal.self, forKey: .totalExpenses, default: 0)
            totalSavings = try container.decode(Decimal.self, forKey: .totalSavings, default: 0)
            remainingMoney = try container.decode(Decimal.self, forKey: .remainingMoney, default: 0)
            transfersExecuted = try container.decode(Bool.self, forKey: .transfersExecuted, default: false)
            createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt)
            updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt)
            remainingDestination = try container.decodeIfPresent(String.self, forKey: .remainingDestination)
            accountSnapshots = try container.decode([AccountSnapshot].self, forKey: .accountSnapshots, default: [])
        }
    }

    public struct AccountSnapshot: Codable, Sendable, Equatable {
        public var accountId: UUID
        public var accountName: String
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
}

// MARK: - Validation

public enum BackupError: Error, Equatable, Sendable {
    /// Written by a build whose format this one can't read correctly.
    case unsupportedFormatVersion(Int)
    /// Restoring it would leave the app with no profile, i.e. back at onboarding.
    case missingProfile
    /// Ids are unique in the store, so a duplicate would silently overwrite another row.
    case duplicateIds
}

extension DiamerisBackup {
    /// Checks the things that would make a restore lose or corrupt data.
    public func validate() throws {
        guard formatVersion <= Self.currentFormatVersion else {
            throw BackupError.unsupportedFormatVersion(formatVersion)
        }
        guard profile != nil else {
            throw BackupError.missingProfile
        }
        let idLists: [[UUID]] = [
            incomes.map(\.id),
            accounts.map(\.id),
            expenses.map(\.id),
            customCategories.map(\.id),
            monthlyRecords.map(\.id)
        ]
        guard idLists.allSatisfy({ Set($0).count == $0.count }) else {
            throw BackupError.duplicateIds
        }
    }
}

// MARK: - JSON

extension DiamerisBackup {
    /// Pretty-printed with sorted keys, so two backups of the same data diff cleanly.
    public func encodedJSON() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(date.formatted(.iso8601))
        }
        return try encoder.encode(self)
    }

    /// Decodes and validates. Dates are accepted with or without fractional seconds.
    public static func decodeJSON(_ data: Data) throws -> DiamerisBackup {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let text = try container.decode(String.self)
            if let date = try? Date(text, strategy: .iso8601) {
                return date
            }
            if let date = try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)) {
                return date
            }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not an ISO 8601 date: \(text)")
        }
        let backup = try decoder.decode(DiamerisBackup.self, from: data)
        try backup.validate()
        return backup
    }
}

// MARK: - Decoding Helpers

extension KeyedDecodingContainer {
    fileprivate func decode<T: Decodable>(_ type: T.Type, forKey key: Key, default defaultValue: @autoclosure () -> T) throws -> T {
        try decodeIfPresent(type, forKey: key) ?? defaultValue()
    }
}
