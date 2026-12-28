import Domain
import Foundation
import Persistence
import SwiftData
import Testing
@testable import Onboarding

/// Onboarding shows the month's transfers and counts them in the balances it saves. Running New
/// Month later the same month must not count them again.
@MainActor
struct NewMonthAfterOnboardingTests {
    let container: ModelContainer
    let viewModel = OnboardingViewModel(keyboardDismissDelay: .zero, keyboardDismisser: {})
    let vault = AccountEntry(name: "Vault", accountType: .savings, isPrimarySavings: true, currentBalance: 500)
    var context: ModelContext { container.mainContext }

    init() throws {
        container = try ModelContainer(
            for: Schema(PersistenceSchema.models),
            configurations: ModelConfiguration(UUID().uuidString, isStoredInMemoryOnly: true)
        )
        viewModel.monthlyIncome = 10_000
        viewModel.expenses[0].amount = 2000
        viewModel.accounts = [AccountEntry(name: "ING", accountType: .primary, isPrimary: true), vault]
        viewModel.remainingMoneyDestination = .primarySavings
    }

    private func savedAccounts() throws -> [AccountEntry] {
        try context.fetch(FetchDescriptor<Account>()).map { $0.toEntry() }
    }

    private func vaultBalance() throws -> Decimal? {
        try savedAccounts().first { $0.id == vault.id }?.currentBalance
    }

    /// Accepts everything New Month suggests, with the same salary.
    private func runNewMonth() throws {
        let accounts = try savedAccounts()
        let start = NewMonthStart(
            accounts: accounts, incomeOnRecord: 10_000, history: try context.monthlyHistory(), now: .now
        )
        try context.applyNewMonth(.planned(
            month: start.month,
            plan: viewModel.transferPlan,
            accounts: accounts,
            reconciledBalances: start.balances,
            transfersExecuted: true,
            plannedAt: .now
        ))
    }

    @Test func `New Month in the month of onboarding leaves the balances as they were`() throws {
        try context.saveOnboarding(viewModel.makeResult())
        #expect(try vaultBalance() == 8500, "500 plus this month's 8000")
        #expect(try context.monthlyHistory().records.map(\.transfersExecuted) == [false], "Onboarding never asks whether they were made")

        try runNewMonth()

        #expect(try vaultBalance() == 8500, "The same month's 8000 must not be added twice")
    }
}
