import Foundation
import Testing
@testable import Domain

struct TransferChecklistTests {
    private let primary = AccountEntry(name: "ING", accountType: .primary, isPrimary: true, currentBalance: 1000)
    private let savings = AccountEntry(name: "Revolut Vault", accountType: .savings, isPrimarySavings: true, currentBalance: 5000)
    private let joint = AccountEntry(name: "Joint", accountType: .joint, currentBalance: 200)
    private let personal = AccountEntry(name: "Pocket", accountType: .personal, currentBalance: 800)

    private func emergency(balance: Decimal) -> AccountEntry {
        AccountEntry(name: "Rainy Day", accountType: .emergency, emergencyMultiplier: 3, currentBalance: balance)
    }

    private var expenses: [ExpenseEntry] {
        [Fixture.expense("Rent", 2000), Fixture.expense("Food", 1500, linkedTo: joint)]
    }

    @Test func `A full emergency fund gets no row, only a note, and savings plus remaining money merge`() throws {
        let accounts = [primary, emergency(balance: 30000), savings, joint, personal]
        let plan = Fixture.plan(income: 10000, expenses: expenses, accounts: accounts, destination: .primarySavings)
        try #require(plan.emergencyAllocation?.amount == 0, "The calculator lists a full fund with 0")

        let checklist = TransferChecklist(plan: plan, accounts: accounts)

        // Available 6500: 1625 saved (all to savings, the fund is full), 4875 remaining to savings.
        #expect(checklist.items.map(\.accountName) == ["Revolut Vault", "Joint"])
        let savingsItem = checklist.items[0]
        #expect(savingsItem.amount == 6500)
        #expect(savingsItem.savingsAmount == 1625)
        #expect(savingsItem.remainingAmount == 4875)
        #expect(savingsItem.isCombined)
        #expect(checklist.items[1].amount == 1500)
        #expect(checklist.items[1].expenseNames == ["Food"])
        #expect(checklist.items[1].isCombined == false)
        #expect(checklist.fullEmergencyFundName == "Rainy Day")
    }

    @Test func `An emergency fund still filling is a transfer, not a note`() {
        let accounts = [primary, emergency(balance: 1000), savings]
        let plan = Fixture.plan(income: 10000, accounts: accounts, destination: .primary)

        let checklist = TransferChecklist(plan: plan, accounts: accounts)

        #expect(checklist.items.map(\.accountName) == ["Rainy Day"])
        #expect(checklist.items.first?.amount == 2500)
        #expect(checklist.fullEmergencyFundName == nil)
    }

    @Test func `Primary is named after the account and keeps the bills plus remaining money kept there`() {
        let accounts = [primary, savings]
        let plan = Fixture.plan(income: 10000, expenses: [Fixture.expense("Rent", 2000)], accounts: accounts, destination: .primary)

        let checklist = TransferChecklist(plan: plan, accounts: accounts)

        #expect(checklist.primary.accountName == "ING")
        #expect(checklist.primary.expenseAmount == 2000)
        #expect(checklist.primary.remainingAmount == 6000)
        #expect(checklist.items.map(\.amount) == [2000], "Only the 25% savings moves")
    }

    @Test func `Remaining money with no account for its destination stays in primary`() {
        let accounts = [primary, savings]
        let plan = Fixture.plan(income: 10000, accounts: accounts, destination: .personal)

        let checklist = TransferChecklist(plan: plan, accounts: accounts)

        #expect(checklist.primary.remainingAmount == 7500)
        #expect(checklist.items.map(\.accountName) == ["Revolut Vault"])
    }

    @Test func `Every unit of income is either transferred or stays in primary`() {
        let accounts = [primary, emergency(balance: 20000), savings, joint, personal]
        let plan = Fixture.plan(income: 10000, expenses: expenses, accounts: accounts, destination: .personal)

        let checklist = TransferChecklist(plan: plan, accounts: accounts)

        #expect(checklist.totalTransferred + checklist.primary.amount == 10000)
        #expect(checklist.items.allSatisfy { $0.amount > 0 })
    }
}
