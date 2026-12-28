import Foundation
import Testing
@testable import Dashboard
import Domain

@MainActor
struct NewMonthFlowModelTests {

    private let primaryId = UUID()
    private let emergencyId = UUID()
    private let savingsId = UUID()
    private let jointId = UUID()
    private let personalId = UUID()

    /// 10000 income, 25% savings (prioritized), remaining → personal.
    /// Rent 2000 stays in primary; Food 1500 is paid from the joint account.
    private func makeDashboard() -> DashboardViewModel {
        let vm = DashboardViewModel()
        vm.monthlyIncome = 10000
        vm.savingsPercentage = 0.25
        vm.remainingMoneyDestination = .personal
        vm.accounts = [
            .fixture(id: primaryId, name: "Primary", type: .primary, isPrimary: true, balance: 1000),
            .fixture(id: emergencyId, name: "Emergency", type: .emergency, emergencyMultiplier: 3.0, balance: 30000),
            .fixture(id: savingsId, name: "Savings", type: .savings, isPrimarySavings: true, balance: 5000),
            .fixture(id: jointId, name: "Joint", type: .joint, balance: 200),
            .fixture(id: personalId, name: "Personal", type: .personal, balance: 800)
        ]
        vm.expenses = [
            .fixture(name: "Rent", amount: 2000),
            .fixture(name: "Food", amount: 1500, linkedAccountId: jointId)
        ]
        return vm
    }

    private func makeFlow(_ dashboard: DashboardViewModel, at date: Date = .testNow) -> NewMonthFlowModel {
        NewMonthFlowModel(dashboard: dashboard, now: date, calendar: .bucharest, clock: { date })
    }

    @Test func `Starts on an empty salary with last month's income one tap away, and the balances on record`() {
        let dashboard = makeDashboard()
        let flow = makeFlow(dashboard)

        #expect(flow.step == .salaryEntry)
        #expect(flow.isFirstStep)
        #expect(flow.income == 0, "The focused field takes the new amount directly")
        #expect(flow.incomeSuggestion == .lastMonth(10000))
        #expect(flow.start.isRerun == false)
        #expect(flow.balances == Dictionary(uniqueKeysWithValues: dashboard.accounts.map { ($0.id, $0.currentBalance) }))

        flow.useSuggestedIncome()

        #expect(flow.income == 10000)
        #expect(flow.canContinue)
    }

    @Test func `Every account except primary is reconciled`() {
        let flow = makeFlow(makeDashboard())

        #expect(flow.reconcilableAccounts.map(\.id) == [emergencyId, savingsId, jointId, personalId])
    }

    @Test(arguments: [
        (Decimal(0), false),
        (Decimal(-100), false),
        (Decimal(string: "0.01")!, true),
        (Decimal(12000), true)
    ])
    func `Salary must be positive to continue`(salary: Decimal, canContinue: Bool) {
        let flow = makeFlow(makeDashboard())
        flow.income = salary

        flow.advance()

        #expect(flow.canContinue == canContinue)
        #expect(flow.step == (canContinue ? .reconcileAccounts : .salaryEntry))
    }

    @Test func `Going back keeps entered salary and balances`() {
        let flow = makeFlow(makeDashboard())
        flow.income = 12000
        flow.advance()
        flow[balanceFor: emergencyId] = 28000
        flow.advance()
        #expect(flow.step == .transferPlan)

        flow.goBack()
        flow.goBack()

        #expect(flow.step == .salaryEntry)
        #expect(flow.income == 12000)
        #expect(flow[balanceFor: emergencyId] == 28000)
    }

    @Test func `Navigation stops at the first and last steps`() {
        let flow = makeFlow(makeDashboard())
        flow.income = 10000
        flow.goBack()
        #expect(flow.step == .salaryEntry)

        flow.advance()
        flow.advance()
        flow.advance()
        #expect(flow.step == .transferPlan)
    }

    @Test func `Changed salary and reconciled balances flow through to the saved record`() throws {
        let dashboard = makeDashboard()
        let flow = makeFlow(dashboard)

        // Step 1: a raise. Step 2: 2000 spent from the emergency fund, 300 from personal,
        // and last month's food bought from Joint left 50 there.
        flow.income = 12000
        flow.advance()
        flow[balanceFor: emergencyId] = 28000
        flow[balanceFor: personalId] = 500
        flow[balanceFor: jointId] = 50
        flow.advance()

        let data = flow.completionData(transfersExecuted: true)
        #expect(data.record.balancesBefore[emergencyId] == 28000)

        // Available = 12000 - 3500 = 8500; savings 25% = 2125, all needed by the emergency fund
        // (target 3 × 12000 = 36000, balance 28000). Remaining 6375 goes to personal.
        let plan = flow.plan
        #expect(plan.availableIncome == 8500)
        #expect(plan.emergencyAllocation?.amount == 2125)
        #expect(plan.remainingMoney == 6375)
        #expect(data.record.totalSavings == 2125)
        #expect(data.record.remainingMoney == 6375)

        let balances = data.record.balancesAfter
        #expect(balances[emergencyId] == 30125, "28000 reconciled + 2125")
        #expect(balances[savingsId] == 5000, "Untouched: emergency took all savings")
        #expect(balances[jointId] == 1550, "50 reconciled + 1500 food transfer, not 200 + 1500")
        #expect(balances[personalId] == 6875, "500 reconciled + 6375 remaining")
        #expect(balances[primaryId] == 2000, "Set to what stays for rent, not accumulated")

        #expect(data.record.month == (try date("2026-11-01")))
        #expect(data.record.plannedAt == .testNow)
        #expect(data.record.transfersExecuted)
        #expect(data.record.income == 12000)
    }

    // MARK: - Re-run

    @Test func `Running New Month twice in a month doesn't count its transfers twice`() throws {
        let dashboard = makeDashboard()
        let first = makeFlow(dashboard)
        first.income = 12000
        first[balanceFor: emergencyId] = 28000
        let firstRecord = first.completionData(transfersExecuted: true).record

        // What the app does after saving: balances become the post-transfer ones, and the record
        // joins the history.
        dashboard.accounts = dashboard.accounts.map { account in
            var account = account
            account.currentBalance = firstRecord.balancesAfter[account.id] ?? account.currentBalance
            return account
        }
        dashboard.monthlyIncome = 12000
        dashboard.monthlyHistory = MonthlyHistory([firstRecord])

        let rerun = makeFlow(dashboard, at: .testNow.addingTimeInterval(3600))
        #expect(rerun.start.isRerun)
        #expect(rerun.start.existingPlan == firstRecord)
        #expect(rerun[balanceFor: emergencyId] == 28000, "The balance before the first run's transfer")
        #expect(rerun.incomeSuggestion == .existingPlan(12000))

        rerun.useSuggestedIncome()
        let rerunRecord = rerun.completionData(transfersExecuted: true).record

        #expect(rerunRecord.balancesAfter == firstRecord.balancesAfter)
        #expect(rerunRecord.month == firstRecord.month)
    }

    // MARK: - Checklist

    @Test func `The checklist is complete only when every transfer is ticked`() {
        let flow = makeFlow(makeDashboard())
        flow.income = 10000
        let checklist = flow.checklist
        // Emergency is full (target 30000), so savings, Joint and personal receive money.
        #expect(checklist.items.map(\.id) == [savingsId, jointId, personalId])
        #expect(checklist.fullEmergencyFundName == "Emergency")
        #expect(flow.allTransfersTicked(in: checklist) == false)

        flow.toggleTransfer(savingsId)
        flow.toggleTransfer(jointId)
        flow.toggleTransfer(personalId)
        #expect(flow.allTransfersTicked(in: checklist))

        flow.toggleTransfer(jointId)
        #expect(flow.allTransfersTicked(in: checklist) == false, "A second tap unticks")
        #expect(flow.completedTransfers(in: checklist) == [savingsId, personalId])
    }

    @Test func `A tick doesn't survive a change to the transfer's amount`() {
        let dashboard = makeDashboard()
        dashboard.savingsPercentage = 0.10
        dashboard.savingsBoostEnabled = true
        dashboard.savingsBoostMultiplier = 3
        let flow = makeFlow(dashboard)
        flow.income = 10000
        for item in flow.checklist.items {
            flow.toggleTransfer(item.id)
        }
        #expect(flow.allTransfersTicked(in: flow.checklist))

        // Turning the boost off moves less to savings and more to personal.
        flow.savingsBoostEnabled = false
        let checklist = flow.checklist

        #expect(flow.allTransfersTicked(in: checklist) == false)
        #expect(flow.completedTransfers(in: checklist) == [jointId], "Only Joint's amount is unchanged")
        #expect(flow.completionData(transfersExecuted: flow.allTransfersTicked(in: checklist)).record.transfersExecuted == false)

        flow.savingsBoostEnabled = true
        #expect(flow.allTransfersTicked(in: flow.checklist), "Back to the amounts that were ticked")
    }

    @Test func `Saving with transfers pending is recorded as such`() {
        let flow = makeFlow(makeDashboard())
        flow.income = 10000

        #expect(flow.completionData(transfersExecuted: false).record.transfersExecuted == false)
    }

    // MARK: - Savings Boost

    @Test func `Boost is not offered when it is off`() {
        let flow = makeFlow(makeDashboard())

        #expect(flow.offersSavingsBoost == false)
        #expect(flow.completionData(transfersExecuted: true).savingsBoostEnabled == nil)
    }

    @Test func `Switching an active boost off lowers this month's savings and is handed back`() {
        let dashboard = makeDashboard()
        dashboard.savingsPercentage = 0.10
        dashboard.savingsBoostEnabled = true
        dashboard.savingsBoostMultiplier = 3
        let flow = makeFlow(dashboard)
        flow.income = 10000

        // Available = 10000 - 3500 = 6500.
        #expect(flow.offersSavingsBoost)
        #expect(flow.plan.totalSavings == 1950, "30% boosted")

        flow.savingsBoostEnabled = false

        #expect(flow.offersSavingsBoost, "Stays offered so it can be switched back on")
        #expect(flow.plan.totalSavings == 650, "Back to the 10% base rate")
        #expect(flow.savingsAllocation.isBoostActive == false)
        #expect(flow.completionData(transfersExecuted: true).savingsBoostEnabled == false)
        #expect(dashboard.savingsBoostEnabled, "The dashboard only changes once the choice is saved")
    }
}
