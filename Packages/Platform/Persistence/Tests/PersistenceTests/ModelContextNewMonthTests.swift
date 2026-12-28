import Foundation
import SwiftData
import Testing
@testable import Persistence

/// New Month's single save: income, balances, boost choice and the month's record.
@MainActor
struct ModelContextNewMonthTests {
    let container: ModelContainer
    var context: ModelContext { container.mainContext }

    init() throws {
        container = try makeInMemoryContainer()
    }

    private static let primary = AccountEntry(name: "ING", accountType: .primary, isPrimary: true, currentBalance: 400)
    private static let joint = AccountEntry(name: "Joint", accountType: .joint, currentBalance: 150)
    private static let savings = AccountEntry(name: "Vault", accountType: .savings, isPrimarySavings: true, currentBalance: 1000)

    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Bucharest")!
        return calendar
    }()

    /// 2026-11-01 09:00 and 2026-11-20 18:00 in Bucharest, and 2026-12-01 08:00.
    private static let novemberFirst = Date(timeIntervalSince1970: 1_793_516_400)
    private static let novemberLate = Date(timeIntervalSince1970: 1_795_190_400)
    private static let decemberFirst = Date(timeIntervalSince1970: 1_796_104_800)

    private func onboard() throws {
        try context.saveOnboarding(OnboardingResult(
            name: "Ana", currencyCode: "RON", incomeName: "Salary", monthlyIncome: 5000,
            expenses: [
                ExpenseEntry(name: "Rent", amount: 1500, icon: "house.fill"),
                ExpenseEntry(name: "Food", amount: 600, icon: "cart.fill", linkedAccountId: Self.joint.id)
            ],
            accounts: [Self.primary, Self.joint, Self.savings],
            savingsAllocation: SavingsAllocationEntry(),
            remainingMoneyDestination: .primarySavings
        ))
    }

    /// The pipeline MainTabView runs: Domain plans from the stored data, Persistence saves it.
    private func plannedRecord(
        income: Decimal,
        reconciledBalances: [UUID: Decimal] = [:],
        at date: Date,
        transfersExecuted: Bool = true
    ) throws -> MonthlyPlanRecord {
        let accounts = try context.all(Account.self).map { $0.toEntry() }
        let plan = TransferCalculator.calculate(
            income: income,
            expenses: try context.all(Expense.self).map { $0.toEntry() },
            allocation: SavingsAllocationEntry(),
            accounts: accounts,
            remainingDestination: .primarySavings
        )
        return MonthlyPlanRecord.planned(
            month: MonthlyHistory.monthStart(of: date, calendar: Self.calendar),
            plan: plan,
            accounts: accounts,
            reconciledBalances: reconciledBalances,
            transfersExecuted: transfersExecuted,
            plannedAt: date
        )
    }

    private func storedBalances() throws -> [UUID: Decimal] {
        Dictionary(uniqueKeysWithValues: try context.all(Account.self).map { ($0.id, $0.currentBalance) })
    }

    // MARK: - Writing

    @Test func newMonthSavesIncomeBalancesAndTheMonthsRecord() throws {
        try onboard()
        let record = try plannedRecord(income: 5200, reconciledBalances: [Self.savings.id: 900], at: Self.novemberFirst)

        try context.applyNewMonth(record, calendar: Self.calendar)

        #expect(try context.all(Income.self).map(\.amount) == [5200])
        let balances = try storedBalances()
        #expect(balances[Self.joint.id] == 750, "Joint keeps its 150 and receives the 600 Food transfer")
        #expect(balances == record.balancesAfter)

        let stored = try #require(try context.monthlyHistory().records.first)
        #expect(try context.all(MonthlyRecord.self).count == 1)
        #expect(stored == record, "Everything read back as it was planned")
        #expect(stored.snapshot(for: Self.savings.id)?.balanceBefore == 900)
    }

    @Test func accountsWithoutASnapshotKeepTheirBalance() throws {
        try onboard()
        var record = try plannedRecord(income: 5000, at: Self.novemberFirst)
        record.accounts.removeAll { $0.accountId == Self.joint.id }

        try context.applyNewMonth(record, calendar: Self.calendar)

        #expect(try storedBalances()[Self.joint.id] == 150)
    }

    // MARK: - One Record per Month

    @Test func rerunningTheSameMonthReplacesItsRecordInPlace() throws {
        try onboard()
        let first = try plannedRecord(income: 5000, at: Self.novemberFirst, transfersExecuted: false)
        try context.applyNewMonth(first, calendar: Self.calendar)
        let firstStored = try #require(try context.all(MonthlyRecord.self).first)
        let firstCreatedAt = firstStored.createdAt

        let rerun = try plannedRecord(income: 6000, at: Self.novemberLate)
        try context.applyNewMonth(rerun, calendar: Self.calendar)

        let records = try context.all(MonthlyRecord.self)
        #expect(records.count == 1)
        let stored = try #require(records.first)
        #expect(stored.id == first.id, "Updated, not replaced by a new row")
        #expect(stored.createdAt == firstCreatedAt)
        #expect(stored.updatedAt == Self.novemberLate)
        #expect(stored.incomeAmount == 6000)
        #expect(stored.transfersExecuted)
        #expect(stored.toEntry().plannedAt == Self.novemberLate)
    }

    @Test func eachMonthKeepsItsOwnRecord() throws {
        try onboard()
        try context.applyNewMonth(try plannedRecord(income: 5000, at: Self.novemberFirst), calendar: Self.calendar)
        try context.applyNewMonth(try plannedRecord(income: 5100, at: Self.decemberFirst), calendar: Self.calendar)

        let history = try context.monthlyHistory()
        #expect(history.records.map(\.income) == [5100, 5000])
        #expect(history.record(for: Self.novemberLate, calendar: Self.calendar)?.income == 5000)
    }

    // MARK: - Pending Transfers

    @Test func markingTransfersDoneChangesOnlyThatMonthsStatus() throws {
        try onboard()
        for date in [Self.novemberFirst, Self.decemberFirst] {
            let record = try plannedRecord(income: 5000, at: date, transfersExecuted: false)
            try context.applyNewMonth(record, calendar: Self.calendar)
        }
        let balances = try storedBalances()

        try context.markTransfersDone(inMonthOf: Self.decemberFirst, calendar: Self.calendar)

        #expect(try context.monthlyHistory().records.map(\.transfersExecuted) == [true, false])
        #expect(try storedBalances() == balances)
    }

    // MARK: - Time Zones

    private static let london: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }()

    @Test func aMonthPlannedInRomaniaIsTheSameMonthInLondon() throws {
        try onboard()
        try context.applyNewMonth(try plannedRecord(income: 5000, at: Self.novemberFirst), calendar: Self.calendar)
        try context.applyNewMonth(try plannedRecord(income: 5000, at: Self.decemberFirst), calendar: Self.calendar)

        let history = try context.monthlyHistory()
        #expect(history.record(for: Self.decemberFirst, calendar: Self.london)?.plannedAt == Self.decemberFirst)
        #expect(history.latest(before: Self.decemberFirst, calendar: Self.london)?.plannedAt == Self.novemberFirst)

        var rerun = try #require(history.records.first)
        rerun.month = MonthlyHistory.monthStart(of: Self.decemberFirst, calendar: Self.london)
        try context.applyNewMonth(rerun, calendar: Self.london)
        #expect(try context.all(MonthlyRecord.self).count == 2, "The re-run replaces December")
    }

    @Test func theExistingNovemberRecordReadsAsNovember() throws {
        let month = try Date("2026-10-31T22:00:00Z", strategy: .iso8601)
        context.insert(MonthlyRecord(month: month, incomeAmount: 5000, totalExpenses: 0, totalSavings: 0, remainingMoney: 5000))

        let history = try context.monthlyHistory()

        for calendar in [Self.calendar, Self.london] {
            #expect(history.record(for: Self.novemberLate, calendar: calendar) != nil)
            #expect(history.record(forMonthBefore: Self.decemberFirst, calendar: calendar) != nil)
        }
    }

    // MARK: - Failure

    @Test func aRejectedMonthRollsBackEveryChange() throws {
        try onboard()
        let balancesBefore = try storedBalances()
        var record = try plannedRecord(income: 5200, reconciledBalances: [Self.savings.id: 1], at: Self.novemberFirst)
        record.income = 0

        #expect(throws: NewMonthError.missingIncome) {
            try context.applyNewMonth(record, savingsBoostEnabled: true, calendar: Self.calendar)
        }

        #expect(context.hasChanges == false, "Nothing left for autosave to persist later")
        #expect(try context.all(MonthlyRecord.self).isEmpty)
        #expect(try context.all(Income.self).map(\.amount) == [5000])
        #expect(try storedBalances() == balancesBefore)
    }

    // MARK: - Savings Boost

    @Test func newMonthSavesTheBoostChoiceOnlyWhenGiven() throws {
        try onboard()
        try context.saveSettings(
            name: "Ana", currencyCode: "RON", remainingMoneyDestination: .primarySavings,
            savingsAllocation: SavingsAllocationEntry(percentage: 0.1, boostEnabled: true, boostMultiplier: 3)
        )

        try context.applyNewMonth(try plannedRecord(income: 8500, at: Self.novemberFirst), calendar: Self.calendar)
        #expect(try context.all(SavingsAllocation.self).first?.boostEnabled == true)

        try context.applyNewMonth(
            try plannedRecord(income: 8500, at: Self.novemberFirst),
            savingsBoostEnabled: false,
            calendar: Self.calendar
        )
        #expect(try context.all(SavingsAllocation.self).first?.boostEnabled == false)
    }
}
