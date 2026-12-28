import Foundation
import Testing
@testable import Dashboard
import Domain
import Utilities

/// The payday design plans the same month as the original one; only what it asks for differs.
@MainActor
struct PaydayDesignTests {
    private let primaryId = UUID()
    private let emergencyId = UUID()
    private let savingsId = UUID()
    private let jointId = UUID()
    private let personalId = UUID()

    private func makeDashboard(paydayDesign: Bool) -> DashboardViewModel {
        let vm = DashboardViewModel()
        vm.usesPaydayDesign = paydayDesign
        vm.monthlyIncome = 10000
        vm.savingsPercentage = 0.25
        vm.remainingMoneyDestination = .personal
        vm.accounts = [
            .fixture(id: primaryId, name: "Primary", type: .primary, isPrimary: true, balance: 1000),
            .fixture(id: emergencyId, name: "Emergency", type: .emergency, emergencyMultiplier: 3.0, balance: 30000),
            .fixture(id: savingsId, name: "Savings", type: .savings, isPrimarySavings: true, balance: 5000),
            .fixture(id: jointId, name: "Joint", type: .joint, balance: 7200),
            .fixture(id: personalId, name: "Personal", type: .personal, balance: 800)
        ]
        vm.expenses = [
            .fixture(name: "Rent", amount: 2000),
            .fixture(name: "Food", amount: 1500, linkedAccountId: jointId)
        ]
        return vm
    }

    private func makeFlow(_ dashboard: DashboardViewModel) -> NewMonthFlowModel {
        NewMonthFlowModel(dashboard: dashboard, now: .testNow, calendar: .bucharest, clock: { .testNow })
    }

    @Test func `Both designs send the same money`() {
        let original = makeFlow(makeDashboard(paydayDesign: false))
        let payday = makeFlow(makeDashboard(paydayDesign: true))
        original.income = 12000
        payday.income = 12000

        #expect(payday.checklist == original.checklist)
    }

    @Test func `Joint and Personal end up with just this month's money, savings keep growing`() {
        let flow = makeFlow(makeDashboard(paydayDesign: true))
        flow.income = 10000

        let balances = flow.completionData(transfersExecuted: true).record.balancesAfter

        #expect(balances[jointId] == 1500)
        #expect(balances[personalId] == 4875)
        #expect(balances[savingsId] == 6625)
        #expect(balances[emergencyId] == 30000)
    }

    @Test func `Only Emergency and Savings balances are asked for`() {
        #expect(makeFlow(makeDashboard(paydayDesign: true)).savingsAccounts.map(\.id) == [emergencyId, savingsId])
    }

    @Test func `The salary typed on the dashboard carries over`() {
        let dashboard = makeDashboard(paydayDesign: true)
        dashboard.salaryDraft = 11000

        #expect(makeFlow(dashboard).income == 11000)
    }

    @Test func `The original design still starts empty with every balance on record`() {
        let dashboard = makeDashboard(paydayDesign: false)
        dashboard.salaryDraft = 11000
        let flow = makeFlow(dashboard)

        #expect(flow.income == 0)
        #expect(flow[balanceFor: jointId] == 7200)
    }

    // MARK: - Redoing a month (both designs)

    @Test(arguments: [true, false])
    func `Redoing a month shows what was sent and keeps unchanged transfers ticked`(paydayDesign: Bool) throws {
        let dashboard = makeDashboard(paydayDesign: paydayDesign)
        let first = makeFlow(dashboard)
        first.income = 10000
        dashboard.monthlyHistory = MonthlyHistory([first.completionData(transfersExecuted: true).record])
        // Food got 500 more expensive.
        dashboard.expenses[1] = .fixture(name: "Food", amount: 2000, linkedAccountId: jointId)

        let redo = makeFlow(dashboard)
        redo.income = 10000
        let joint = try #require(redo.checklist.items.first { $0.id == jointId })

        #expect(redo.sentAmounts[jointId] == 1500)
        #expect(redo.isTicked(joint) == false, "500 still to send")
        #expect(joint.sentText(1500, currency: .ron)?.contains("500") == true)
        #expect(dashboard.monthSummary(now: .testNow, calendar: .bucharest).expensesChanged)

        dashboard.expenses[1] = .fixture(name: "Food", amount: 1500, linkedAccountId: jointId)
        #expect(redo.allTransfersTicked(in: redo.checklist), "Same amounts as already sent")
        #expect(dashboard.monthSummary(now: .testNow, calendar: .bucharest).expensesChanged == false)
    }

    @Test func `A month still pending has nothing sent yet`() {
        let dashboard = makeDashboard(paydayDesign: true)
        let first = makeFlow(dashboard)
        first.income = 10000
        dashboard.monthlyHistory = MonthlyHistory([first.completionData(transfersExecuted: false).record])

        #expect(makeFlow(dashboard).sentAmounts.isEmpty)
    }

    @Test func `The list keeps its order once the month is saved`() {
        let dashboard = makeDashboard(paydayDesign: true)
        // Personal is stored before Joint.
        dashboard.accounts.swapAt(3, 4)
        let flow = makeFlow(dashboard)
        flow.income = 10000

        let saved = TransferChecklist(record: flow.completionData(transfersExecuted: true).record)

        #expect(flow.checklist.items.map(\.accountName) == ["Savings", "Joint", "Personal"])
        #expect(saved.items.map(\.accountName) == flow.checklist.items.map(\.accountName))
    }

    @Test func `Ticks survive a relaunch but not a redo`() {
        let flow = makeFlow(makeDashboard(paydayDesign: true))
        flow.income = 10000
        var record = flow.completionData(transfersExecuted: false).record
        var ticks = TickedTransfers()
        ticks.toggle(savingsId, in: record)
        ticks.toggle(jointId, in: record)
        ticks.toggle(jointId, in: record)

        let relaunched = TickedTransfers(rawValue: ticks.rawValue)
        #expect(relaunched.ids(for: record) == [savingsId])

        record.plannedAt.addTimeInterval(60)
        #expect(relaunched.ids(for: record).isEmpty)
    }
}
