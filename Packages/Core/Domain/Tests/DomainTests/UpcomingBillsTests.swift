import Foundation
import Testing
@testable import Domain

struct UpcomingBillsTests {
    private let primary = AccountEntry(name: "ING", accountType: .primary, isPrimary: true)
    private let vault = AccountEntry(name: "Vault", accountType: .savings, isPrimarySavings: true)

    private func annual(
        _ name: String,
        _ amount: Decimal,
        due month: Int?,
        linkedTo accountId: UUID? = nil,
        enabled: Bool = true
    ) -> ExpenseEntry {
        ExpenseEntry(
            name: name,
            amount: amount,
            frequency: .annual,
            icon: "doc",
            linkedAccountId: accountId,
            isEnabled: enabled,
            dueMonth: month
        )
    }

    private func bills(_ expenses: [ExpenseEntry]) -> UpcomingBills {
        UpcomingBills(expenses: expenses, accounts: [primary, vault], now: .testNow, calendar: .bucharest)
    }

    @Test func `Bills are sorted by how soon they fall due, counting from this month`() throws {
        // Now is November 2026.
        let result = bills([
            annual("Insurance", 1200, due: 3),
            annual("Gym", 900, due: 10),
            annual("Property tax", 600, due: 11),
        ])

        #expect(result.dated.map(\.name) == ["Property tax", "Insurance", "Gym"])
        #expect(result.dated.map(\.monthsUntilDue) == [0, 4, 11])
        #expect(result.dated.map(\.nextDueDate) == [
            try date("2026-11-01"), try date("2027-03-01"), try date("2027-10-01"),
        ])
    }

    @Test func `The monthly set-aside spreads the bill over the months left`() {
        let result = bills([
            annual("Insurance", 1200, due: 3),
            annual("Gym", 900, due: 10),
            annual("Property tax", 600, due: 11),
        ])

        #expect(result.dated.map(\.monthlySetAside) == [nil, 300, Decimal(string: "81.82")], "Due now needs the whole amount; 900 ÷ 11 rounds to cents")
    }

    @Test func `Bills without a due month are listed separately by name`() {
        let result = bills([annual("Web domain", 100, due: nil), annual("Antivirus", 200, due: nil), annual("Insurance", 1200, due: 3)])

        #expect(result.undated.map(\.name) == ["Antivirus", "Web domain"])
        #expect(result.undated.allSatisfy { $0.monthsUntilDue == nil && $0.monthlySetAside == nil })
        #expect(result.dated.map(\.name) == ["Insurance"])
    }

    @Test func `Monthly and switched-off expenses aren't upcoming bills`() {
        let result = bills([
            ExpenseEntry(name: "Rent", amount: 3000, frequency: .monthly, icon: "house", dueMonth: 2),
            annual("Old gym", 900, due: 1, enabled: false),
        ])

        #expect(result.isEmpty)
    }

    @Test func `Only bills linked to another existing account stop being paid from primary`() {
        let result = bills([
            annual("Insurance", 1200, due: 3, linkedTo: vault.id),
            annual("Tax", 600, due: 5, linkedTo: primary.id),
            annual("Gym", 900, due: 6, linkedTo: UUID()),
            annual("Domain", 100, due: nil),
        ])

        #expect(result.dated.first?.fundingAccountName == "Vault")
        #expect(result.paidFromPrimary.map(\.name) == ["Tax", "Gym", "Domain"], "Linked to primary or to a deleted account stays in primary")
        #expect(result.paidFromPrimaryTotal == 1600)
    }
}
