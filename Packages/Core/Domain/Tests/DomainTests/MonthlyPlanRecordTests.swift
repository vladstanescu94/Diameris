import Foundation
import Testing
@testable import Domain

struct MonthlyPlanRecordTests {
    private let primary = AccountEntry(name: "ING", accountType: .primary, isPrimary: true, currentBalance: 1000)
    private let emergency = AccountEntry(name: "Rainy Day", accountType: .emergency, emergencyMultiplier: 3, currentBalance: 30000)
    private let savings = AccountEntry(name: "Vault", accountType: .savings, isPrimarySavings: true, currentBalance: 5000)
    private let joint = AccountEntry(name: "Joint", accountType: .joint, currentBalance: 200)

    @Test func `The record holds each account before, moved and after, and adds up to the income`() throws {
        let accounts = [primary, emergency, savings, joint]
        let plan = Fixture.plan(
            income: 10000,
            expenses: [Fixture.expense("Rent", 2000), Fixture.expense("Food", 1500, linkedTo: joint)],
            accounts: accounts,
            destination: .primarySavings
        )
        // Step 2: 100 left in Joint, 4000 in savings after spending.
        let reconciled = [joint.id: Decimal(100), savings.id: 4000]
        let month = MonthlyHistory.monthStart(of: .testNow, calendar: .bucharest)

        let record = MonthlyPlanRecord.planned(
            month: month,
            plan: plan,
            accounts: accounts,
            reconciledBalances: reconciled,
            transfersExecuted: true,
            plannedAt: .testNow
        )

        #expect(record.month == month)
        #expect(record.income == 10000)
        #expect(record.totalExpenses == 3500)
        #expect(record.totalSavings == 1625)
        #expect(record.remainingMoney == 4875)
        #expect(record.remainingDestination == .primarySavings)

        let vault = try #require(record.snapshot(for: savings.id))
        #expect(vault.balanceBefore == 4000, "Reconciled, not the 5000 on record")
        #expect(vault.transferAmount == 6500, "1625 savings + 4875 remaining")
        #expect(vault.balanceAfter == 10500)

        let jointSnapshot = try #require(record.snapshot(for: joint.id))
        #expect(jointSnapshot.balanceBefore + jointSnapshot.transferAmount == jointSnapshot.balanceAfter)

        let primarySnapshot = try #require(record.snapshot(for: primary.id))
        #expect(primarySnapshot.transferAmount == -8000)
        #expect(primarySnapshot.balanceAfter == 2000)

        #expect(record.snapshot(for: emergency.id)?.transferAmount == 0)
        #expect(record.balancesAfter == BalanceReconciler.updatedBalances(plan: plan, accounts: accounts, reconciledBalances: reconciled))
    }

    // MARK: - History

    @Test func `History finds the record of a date's calendar month and the latest earlier one`() throws {
        let calendar = Calendar.bucharest
        let september = try record(month: "2026-09-01", income: 8000)
        let october = try record(month: "2026-10-01", income: 8500)
        let november = try record(month: "2026-11-01", income: 9000)
        let history = MonthlyHistory([september, november, october])

        #expect(history.records.map(\.income) == [9000, 8500, 8000], "Newest first")
        #expect(history.record(for: .testNow, calendar: calendar) == november)
        #expect(history.latest(before: .testNow, calendar: calendar) == october)
        #expect(history.record(for: try date("2026-12-01"), calendar: calendar) == nil)
        #expect(history.latest(before: try date("2026-09-15"), calendar: calendar) == nil)
    }

    @Test func `History finds the record of the month before a date`() throws {
        let calendar = Calendar.bucharest
        let september = try record(month: "2026-09-01", income: 8000)
        let history = MonthlyHistory([september])

        #expect(history.record(forMonthBefore: try date("2026-10-31"), calendar: calendar) == september)
        #expect(history.record(forMonthBefore: .testNow, calendar: calendar) == nil, "September is two months before")
    }

    // MARK: - Recorded vs live plan

    @Test func `A month's recorded plan wins over the live plan`() throws {
        let primary = AccountEntry(name: "ING", accountType: .primary, isPrimary: true)
        let livePlan = Fixture.plan(income: 5_000, allocation: Fixture.prioritized(0), accounts: [primary], destination: .personal)
        var november = try record(month: "2026-11-01", income: 9000)
        november.totalExpenses = 9500
        let history = MonthlyHistory([november])

        let recorded = history.plan(for: .testNow, livePlan: livePlan, calendar: .bucharest)
        #expect(recorded.record == november)
        #expect(recorded.income == 9000)
        #expect(recorded.remainingMoney == 9000)
        #expect(recorded.remainingDestination == .primary, "The plan's destination, not today's setting")
        #expect(recorded.shortfall == 500)

        let live = history.plan(for: try date("2026-12-03"), livePlan: livePlan, calendar: .bucharest)
        #expect(live == MonthPlanFigures(livePlan: livePlan))
        #expect(live.isRecorded == false)
        #expect(live.remainingMoney == 5_000)
        #expect(live.remainingDestination == .personal)
    }

    @Test func `A record saved before destinations were stored takes the live plan's destination`() throws {
        let primary = AccountEntry(name: "ING", accountType: .primary, isPrimary: true)
        let livePlan = Fixture.plan(income: 5_000, accounts: [primary], destination: .personal)
        var november = try record(month: "2026-11-01", income: 9000)
        november.remainingDestination = nil

        let plan = MonthlyHistory([november]).plan(for: .testNow, livePlan: livePlan, calendar: .bucharest)

        #expect(plan.remainingDestination == .personal)
    }

    @Test func `A month starts at local midnight on its first day`() throws {
        let start = MonthlyHistory.monthStart(of: .testNow, calendar: .bucharest)

        #expect(start == (try date("2026-11-01")))
    }

    private func record(month: String, income: Decimal) throws -> MonthlyPlanRecord {
        MonthlyPlanRecord(
            month: try date(month),
            income: income,
            totalExpenses: 0,
            totalSavings: 0,
            remainingMoney: income,
            remainingDestination: .primary,
            transfersExecuted: true,
            plannedAt: try date(month),
            accounts: []
        )
    }
}

// MARK: - Dates

extension Calendar {
    static var bucharest: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Bucharest")!
        return calendar
    }
}

extension Date {
    /// 2026-11-14 15:30 in Bucharest.
    static let testNow = Date(timeIntervalSince1970: 1_794_663_000)
}

/// Local midnight in Bucharest for a "yyyy-MM-dd" day.
func date(_ day: String) throws -> Date {
    let parts = day.split(separator: "-").compactMap { Int($0) }
    let components = DateComponents(year: parts[0], month: parts[1], day: parts[2])
    return try #require(Calendar.bucharest.date(from: components))
}
