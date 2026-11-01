import Foundation
import SwiftData
import Testing
@testable import Persistence

/// Exercises the app's SwiftData write paths against a fresh in-memory store per test.
@MainActor
struct ModelContextWritesTests {
    let container: ModelContainer
    var context: ModelContext { container.mainContext }

    init() throws {
        container = try makeInMemoryContainer()
    }

    private func all<T: PersistentModel>(_ type: T.Type) throws -> [T] {
        try context.all(type)
    }

    // MARK: - Onboarding

    private static let primary = AccountEntry.primary()
    private static let joint = AccountEntry(name: "Joint", accountType: .joint, currentBalance: 150)

    private static func onboardingResult(name: String = "Ana") -> OnboardingResult {
        OnboardingResult(
            name: name,
            currencyCode: "EUR",
            incomeName: "Salary",
            monthlyIncome: 5000,
            expenses: [
                ExpenseEntry(name: "Rent", amount: 1500, icon: "house.fill"),
                ExpenseEntry(name: "Food", amount: 600, icon: "cart.fill", linkedAccountId: joint.id)
            ],
            accounts: [primary, joint],
            savingsAllocation: SavingsAllocationEntry(percentage: 0.3, allocationMode: .split),
            remainingMoneyDestination: .personal
        )
    }

    @Test func saveOnboardingPersistsTheWholeResult() throws {
        try context.saveOnboarding(Self.onboardingResult())

        let profile = try #require(try all(UserProfile.self).first)
        #expect(profile.name == "Ana")
        #expect(profile.currencyCode == "EUR")
        #expect(profile.remainingMoneyDestination == .personal)

        #expect(try all(Income.self).map(\.amount) == [5000])

        let accounts = try all(Account.self).sorted { $0.sortOrder < $1.sortOrder }
        #expect(accounts.map(\.name) == [Self.primary.name, "Joint"])
        #expect(accounts.map(\.currentBalance) == [Self.primary.currentBalance, 150])

        let allocation = try #require(try all(SavingsAllocation.self).first)
        #expect(allocation.percentage == 0.3)
        #expect(allocation.allocationMode == .split)
    }

    @Test func onboardingExpenseLinksResolveToStoredAccounts() throws {
        try context.saveOnboarding(Self.onboardingResult())

        let food = try #require(try all(Expense.self).first { $0.name == "Food" })
        let linkedId = try #require(food.linkedAccountId)
        let accountIds = Set(try all(Account.self).map(\.id))
        #expect(accountIds.contains(linkedId), "Food must still point at the stored Joint account")
    }

    @Test func rerunningOnboardingReplacesExistingData() throws {
        try context.saveOnboarding(Self.onboardingResult(name: "First"))
        try context.insertCustomCategory(id: UUID(), name: "Pets", icon: "pawprint", colorHex: "#FF0000")

        try context.saveOnboarding(Self.onboardingResult(name: "Second"))

        #expect(try all(UserProfile.self).map(\.name) == ["Second"])
        #expect(try all(Income.self).count == 1)
        #expect(try all(Account.self).count == 2)
        #expect(try all(Expense.self).count == 2)
        #expect(try all(SavingsAllocation.self).count == 1)
        #expect(try all(CustomCategory.self).isEmpty)
    }

    @Test func rerunningOnboardingKeepsMonthlyHistoryAndPayday() throws {
        try context.saveOnboarding(Self.onboardingResult(name: "First"))
        let record = MonthlyRecord(month: .now, incomeAmount: 5000, totalExpenses: 2100, totalSavings: 900, remainingMoney: 2000)
        context.insert(record)
        try #require(try all(UserProfile.self).first).payday = PaydaySettings(workingDay: 6, reminderEnabled: true)
        try context.save()

        try context.saveOnboarding(Self.onboardingResult(name: "Second"))

        #expect(try all(MonthlyRecord.self).map(\.id) == [record.id])
        #expect(try all(MonthlyRecord.self).first?.incomeAmount == 5000)
        let profile = try #require(try all(UserProfile.self).first)
        #expect(profile.name == "Second")
        #expect(profile.payday == PaydaySettings(workingDay: 6, reminderEnabled: true))
    }

    @Test func aFirstOnboardingHasNoPayday() throws {
        try context.saveOnboarding(Self.onboardingResult())
        #expect(try all(UserProfile.self).first?.payday == PaydaySettings())
    }

    @Test func deleteAllDataEmptiesEveryModel() throws {
        try context.saveOnboarding(Self.onboardingResult())
        try context.insertCustomCategory(id: UUID(), name: "Pets", icon: "pawprint", colorHex: "#FF0000")
        context.insert(MonthlyRecord(month: .now, incomeAmount: 5000, totalExpenses: 2100, totalSavings: 900, remainingMoney: 2000))
        try context.save()
        for model in PersistenceSchema.models {
            try #require(try !all(model).isEmpty, "\(model) must be seeded for this test to prove anything")
        }

        try context.deleteAllData()

        for model in PersistenceSchema.models {
            #expect(try all(model).isEmpty, "\(model) should be empty")
        }
    }

    @Test func aWriteThatFailsMidwayLeavesNothingForALaterSave() throws {
        try context.saveOnboarding(Self.onboardingResult())
        struct SimulatedFailure: Error {}

        #expect(throws: SimulatedFailure.self) {
            try context.allOrNothing {
                try context.deleteAllModels()
                throw SimulatedFailure()
            }
        }
        #expect(context.hasChanges == false)

        try context.insertCustomCategory(id: UUID(), name: "Pets", icon: "pawprint", colorHex: "#FF0000")
        #expect(try all(UserProfile.self).map(\.name) == ["Ana"])
        #expect(try all(Expense.self).count == 2)
        #expect(try all(Account.self).count == 2)
    }

    // MARK: - Expenses

    @Test func updateExpenseChangesOnlyTheMatchingExpense() throws {
        let rent = ExpenseEntry(name: "Rent", amount: 1500, icon: "house.fill")
        let gym = ExpenseEntry(name: "Gym", amount: 100, icon: "figure.run")
        try context.insertExpense(rent)
        try context.insertExpense(gym)

        var edited = rent
        edited.amount = 1700
        edited.frequency = .annual
        edited.notes = "New lease"
        try context.updateExpense(edited)

        let stored = Dictionary(uniqueKeysWithValues: try all(Expense.self).map { ($0.id, $0.toEntry()) })
        #expect(stored[rent.id] == edited)
        #expect(stored[gym.id] == gym)
    }

    @Test func dueMonthIsStoredUpdatedAndCleared() throws {
        let insurance = ExpenseEntry(name: "RCA", amount: 1200, frequency: .annual, icon: "car.fill", dueMonth: 3)
        try context.insertExpense(insurance)
        #expect(try all(Expense.self).first?.toEntry().dueMonth == 3)

        var edited = insurance
        edited.dueMonth = 11
        try context.updateExpense(edited)
        #expect(try all(Expense.self).first?.dueMonth == 11)

        edited.dueMonth = nil
        try context.updateExpense(edited)
        #expect(try all(Expense.self).first?.dueMonth == nil)
    }

    @Test func updatingAMissingExpenseThrowsNotFound() throws {
        let missing = ExpenseEntry(name: "Ghost", amount: 1, icon: "questionmark")
        #expect(throws: PersistenceError.notFound(missing.id)) {
            try context.updateExpense(missing)
        }
    }

    @Test func deleteAndToggleExpenseById() throws {
        let rent = ExpenseEntry(name: "Rent", amount: 1500, icon: "house.fill")
        let gym = ExpenseEntry(name: "Gym", amount: 100, icon: "figure.run")
        try context.insertExpense(rent)
        try context.insertExpense(gym)

        try context.setExpenseEnabled(id: gym.id, isEnabled: false)
        try context.deleteExpense(id: rent.id)
        try context.deleteExpense(id: UUID()) // unknown id: no-op, no throw

        let remaining = try all(Expense.self)
        #expect(remaining.map(\.id) == [gym.id])
        #expect(remaining.first?.isEnabled == false)
    }

    @Test func deletingACategoryUncategorizesItsExpenses() throws {
        let id = UUID()
        try context.insertCustomCategory(id: id, name: "Pets", icon: "pawprint", colorHex: "#FF0000")
        try context.insertExpense(ExpenseEntry(name: "Vet", amount: 90, icon: "cross", categoryId: id))
        try context.insertExpense(ExpenseEntry(name: "Rent", amount: 1500, icon: "house", categoryId: ExpenseCategory.housing.id))

        try context.deleteCustomCategory(id: id)

        #expect(try all(CustomCategory.self).isEmpty)
        let categories = Dictionary(uniqueKeysWithValues: try all(Expense.self).map { ($0.name, $0.categoryId) })
        #expect(categories == ["Vet": nil, "Rent": ExpenseCategory.housing.id])
    }

    // MARK: - Settings

    @Test func saveSettingsRoundTripsProfileAndAllocation() throws {
        try context.saveOnboarding(Self.onboardingResult())
        let allocation = SavingsAllocationEntry(
            percentage: 0.2,
            boostEnabled: true,
            boostMultiplier: 2,
            allocationMode: .split,
            savingsInputMode: .fixedAmount,
            fixedAmount: 300,
            splitEmergencyInputMode: .percentage,
            splitEmergencyAmount: 50,
            splitEmergencyPercentage: 0.12,
            splitSavingsInputMode: .fixedAmount,
            splitSavingsAmount: 250,
            splitSavingsPercentage: 0.18
        )

        try context.saveSettings(
            name: "Ana Maria",
            currencyCode: "RON",
            remainingMoneyDestination: .primary,
            savingsAllocation: allocation
        )

        let profile = try #require(try all(UserProfile.self).first)
        #expect(profile.name == "Ana Maria")
        #expect(profile.currencyCode == "RON")
        #expect(profile.remainingMoneyDestination == .primary)

        let stored = try #require(try all(SavingsAllocation.self).first).toEntry()
        #expect(try all(SavingsAllocation.self).count == 1)
        #expect(stored.percentage == allocation.percentage)
        #expect(stored.boostEnabled == allocation.boostEnabled)
        #expect(stored.boostMultiplier == allocation.boostMultiplier)
        #expect(stored.allocationMode == allocation.allocationMode)
        #expect(stored.savingsInputMode == allocation.savingsInputMode)
        #expect(stored.fixedAmount == allocation.fixedAmount)
        #expect(stored.splitEmergencyInputMode == allocation.splitEmergencyInputMode)
        #expect(stored.splitEmergencyAmount == allocation.splitEmergencyAmount)
        #expect(stored.splitEmergencyPercentage == allocation.splitEmergencyPercentage)
        #expect(stored.splitSavingsInputMode == allocation.splitSavingsInputMode)
        #expect(stored.splitSavingsAmount == allocation.splitSavingsAmount)
        #expect(stored.splitSavingsPercentage == allocation.splitSavingsPercentage)
    }

    @Test func saveSettingsStoresThePayday() throws {
        try context.saveOnboarding(Self.onboardingResult())

        try context.saveSettings(
            name: "Ana", currencyCode: "RON", remainingMoneyDestination: .primary,
            savingsAllocation: SavingsAllocationEntry(), payday: PaydaySettings(workingDay: 7, reminderEnabled: true)
        )

        let profile = try #require(try all(UserProfile.self).first)
        #expect(profile.paydayWorkingDay == 7)
        #expect(profile.paydayReminderEnabled)
    }

    @Test func saveSettingsWithoutAPaydayKeepsTheStoredOne() throws {
        try context.saveOnboarding(Self.onboardingResult())
        try #require(try all(UserProfile.self).first).payday = PaydaySettings(workingDay: 4)
        try context.save()

        try context.saveSettings(
            name: "Ana", currencyCode: "RON", remainingMoneyDestination: .primary,
            savingsAllocation: SavingsAllocationEntry()
        )

        #expect(try all(UserProfile.self).first?.paydayWorkingDay == 4)
    }

    @Test(arguments: [0, 11, -1])
    func anInvalidPaydayIsStoredAsNotSet(day: Int) throws {
        try context.saveOnboarding(Self.onboardingResult())
        let profile = try #require(try all(UserProfile.self).first)

        profile.payday = PaydaySettings(workingDay: day)

        #expect(profile.paydayWorkingDay == nil)
    }

    @Test func saveSettingsCreatesTheAllocationWhenMissing() throws {
        try context.saveSettings(
            name: "Ana",
            currencyCode: "EUR",
            remainingMoneyDestination: .personal,
            savingsAllocation: SavingsAllocationEntry(percentage: 0.4)
        )

        #expect(try all(SavingsAllocation.self).map(\.percentage) == [0.4])
    }

    @Test func markingAPrimarySavingsAccountClearsTheOthers() throws {
        let first = AccountEntry(name: "Savings A", accountType: .savings, isPrimarySavings: true)
        let second = AccountEntry(name: "Savings B", accountType: .savings)
        try context.saveOnboarding(OnboardingResult(
            name: "Ana", currencyCode: "EUR", incomeName: "Salary", monthlyIncome: 1000,
            expenses: [], accounts: [first, second],
            savingsAllocation: SavingsAllocationEntry(), remainingMoneyDestination: .primarySavings
        ))

        var promoted = second
        promoted.isPrimarySavings = true
        promoted.currentBalance = 75
        try context.updateAccount(promoted)

        let stored = Dictionary(uniqueKeysWithValues: try all(Account.self).map { ($0.id, $0) })
        #expect(stored[second.id]?.isPrimarySavings == true)
        #expect(stored[second.id]?.currentBalance == 75)
        #expect(stored[first.id]?.isPrimarySavings == false)
    }

    // MARK: - Settings rules

    private static let emergency = AccountEntry(name: "Emergency", accountType: .emergency, emergencyMultiplier: 3)
    private static let savings = AccountEntry(name: "Savings", accountType: .savings, isPrimarySavings: true)

    private func onboardWithEveryRole() throws {
        try context.saveOnboarding(OnboardingResult(
            name: "Ana", currencyCode: "RON", incomeName: "Salary", monthlyIncome: 8500,
            expenses: [], accounts: [Self.primary, Self.emergency, Self.savings],
            savingsAllocation: SavingsAllocationEntry(), remainingMoneyDestination: .primarySavings
        ))
    }

    /// A primary account turned into auto-save savings would receive its own savings, which the
    /// reconciler then overwrites — the month's savings would vanish from every balance.
    @Test func thePrimaryAccountKeepsItsRole() throws {
        try onboardWithEveryRole()
        var edited = Self.primary
        edited.accountType = .savings
        edited.isPrimarySavings = true

        try context.updateAccount(edited)

        let stored = try #require(try all(Account.self).first { $0.id == Self.primary.id })
        #expect(stored.accountType == .primary)
        #expect(stored.isPrimarySavings == false)
        #expect(try all(Account.self).first { $0.id == Self.savings.id }?.isPrimarySavings == true)
    }

    @Test func aSecondEmergencyAccountIsRejected() throws {
        try onboardWithEveryRole()
        var edited = Self.savings
        edited.accountType = .emergency

        #expect(throws: PersistenceError.accountTypeNotAllowed(.emergency)) {
            try context.updateAccount(edited)
        }
        #expect(try all(Account.self).first { $0.id == Self.savings.id }?.accountType == .savings)
    }

    @Test func saveSettingsTurnsOffABoostAboveAvailableIncome() throws {
        try onboardWithEveryRole()

        try context.saveSettings(
            name: "Ana", currencyCode: "RON", remainingMoneyDestination: .primarySavings,
            savingsAllocation: SavingsAllocationEntry(percentage: 0.5, boostEnabled: true, boostMultiplier: 3)
        )

        #expect(try all(SavingsAllocation.self).first?.boostEnabled == false)
    }

    // MARK: - Savings Boost

    @Test func savingsBoostCanBeTurnedOffOnItsOwn() throws {
        try onboardWithEveryRole()
        try context.saveSettings(
            name: "Ana", currencyCode: "RON", remainingMoneyDestination: .primarySavings,
            savingsAllocation: SavingsAllocationEntry(percentage: 0.1, boostEnabled: true, boostMultiplier: 3)
        )

        try context.setSavingsBoostEnabled(false)

        let allocation = try #require(try all(SavingsAllocation.self).first)
        #expect(!allocation.boostEnabled)
        #expect(allocation.percentage == 0.1)
        #expect(allocation.boostMultiplier == 3)
    }

    @Test func savingsBoostIsNotTurnedOnAboveAvailableIncome() throws {
        try onboardWithEveryRole()
        try context.saveSettings(
            name: "Ana", currencyCode: "RON", remainingMoneyDestination: .primarySavings,
            savingsAllocation: SavingsAllocationEntry(percentage: 0.5, boostMultiplier: 3)
        )

        try context.setSavingsBoostEnabled(true)

        #expect(try all(SavingsAllocation.self).first?.boostEnabled == false)
    }

    @Test func saveSettingsKeepsRemainingMoneyInPrimaryWhenTheDestinationHasNoAccount() throws {
        try onboardWithEveryRole()

        try context.saveSettings(
            name: "Ana", currencyCode: "RON", remainingMoneyDestination: .personal,
            savingsAllocation: SavingsAllocationEntry()
        )

        #expect(try all(UserProfile.self).first?.remainingMoneyDestination == .primary)
    }
}
