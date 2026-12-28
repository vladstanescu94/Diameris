import Foundation
import Testing
@testable import Dashboard
import Domain

@MainActor
struct MonthSummaryTests {

    /// A full emergency fund after the month's transfer: the live plan now sends everything to
    /// savings, which is not what the user transferred.
    private func makeDashboard() -> DashboardViewModel {
        let vm = DashboardViewModel()
        vm.monthlyIncome = 10000
        vm.savingsPercentage = 0.25
        vm.remainingMoneyDestination = .personal
        vm.accounts = [
            .fixture(name: "Primary", type: .primary, isPrimary: true, balance: 2000),
            .fixture(name: "Emergency", type: .emergency, emergencyMultiplier: 3.0, balance: 30000)
        ]
        vm.expenses = [.fixture(name: "Rent", amount: 2000)]
        return vm
    }

    private func novemberRecord(transfersExecuted: Bool = true) throws -> MonthlyPlanRecord {
        MonthlyPlanRecord(
            month: try date("2026-11-01"),
            income: 10000,
            totalExpenses: 2000,
            totalSavings: 2000,
            remainingMoney: 6000,
            remainingDestination: .primarySavings,
            transfersExecuted: transfersExecuted,
            plannedAt: try date("2026-11-01"),
            accounts: []
        )
    }

    @Test func `This month's saved plan is shown instead of the live estimate`() throws {
        let dashboard = makeDashboard()
        let record = try novemberRecord()
        dashboard.monthlyHistory = MonthlyHistory([record])

        let summary = dashboard.monthSummary(now: .testNow, calendar: .bucharest)

        #expect(summary.savings == 2000, "What was transferred; the live plan would say 0")
        #expect(summary.remainingMoney == 6000)
        #expect(summary.remainingDestination == .primarySavings, "The plan's destination, not today's setting")
        #expect(summary.status == .planned(month: record.midMonth, plannedAt: record.plannedAt, transfersExecuted: true))
    }

    @Test func `Without a plan this month the live plan is shown and marked as not planned`() throws {
        let dashboard = makeDashboard()
        dashboard.monthlyHistory = MonthlyHistory([try novemberRecord()])

        let summary = dashboard.monthSummary(now: try date("2026-12-03"), calendar: .bucharest)

        #expect(summary.status == .notPlanned)
        #expect(summary.savings == dashboard.transferPlan.totalSavings)
        #expect(summary.remainingDestination == .personal)
    }

    @Test func `A plan saved with transfers pending says so`() throws {
        let dashboard = makeDashboard()
        dashboard.monthlyHistory = MonthlyHistory([try novemberRecord(transfersExecuted: false)])

        let summary = dashboard.monthSummary(now: .testNow, calendar: .bucharest)

        guard case .planned(_, _, let transfersExecuted) = summary.status else {
            Issue.record("Expected a planned month, got \(summary.status)")
            return
        }
        #expect(transfersExecuted == false)
        #expect(summary.hasPendingTransfers)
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
