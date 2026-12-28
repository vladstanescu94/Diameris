import SwiftUI
import DesignSystem
import Utilities

public struct DashboardView: View {
    @Bindable var viewModel: DashboardViewModel
    var onSettingsTapped: (() -> Void)?
    var onDevToolsTapped: (() -> Void)?
    var onTurnOffSavingsBoost: (() -> Void)?
    var onMarkTransfersDone: (() -> Void)?
    /// Saves a month planned on the payday dashboard; returns false when the save failed.
    var onPlanMonth: ((NewMonthCompletionData) -> Bool)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        viewModel: DashboardViewModel,
        onSettingsTapped: (() -> Void)? = nil,
        onDevToolsTapped: (() -> Void)? = nil,
        onTurnOffSavingsBoost: (() -> Void)? = nil,
        onMarkTransfersDone: (() -> Void)? = nil,
        onPlanMonth: ((NewMonthCompletionData) -> Bool)? = nil
    ) {
        self.viewModel = viewModel
        self.onSettingsTapped = onSettingsTapped
        self.onDevToolsTapped = onDevToolsTapped
        self.onTurnOffSavingsBoost = onTurnOffSavingsBoost
        self.onMarkTransfersDone = onMarkTransfersDone
        self.onPlanMonth = onPlanMonth
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                dashboardBody
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(viewModel.currentMonthDisplay)
            .toolbar {
                toolbarButtons
            }
        }
    }
}

// MARK: - Toolbar

private extension DashboardView {
    @ToolbarContentBuilder
    var toolbarButtons: some ToolbarContent {
        // One system item per button (not an HStack in a single item) so each keeps its own hit target.
        ToolbarItemGroup(placement: .topBarTrailing) {
            if let onSettingsTapped {
                Button("Settings".localized, systemImage: "gearshape", action: onSettingsTapped)
            }

            #if DEBUG
            if let onDevToolsTapped {
                Button("Developer Tools".localized, systemImage: "hammer.fill", action: onDevToolsTapped)
            }
            #endif
        }
    }
}

// MARK: - Content

private extension DashboardView {
    @ViewBuilder
    var dashboardBody: some View {
        if viewModel.hasCompletedOnboarding, viewModel.usesPaydayDesign {
            VStack(spacing: Spacing.md) {
                PaydayDashboard(
                    viewModel: viewModel,
                    onMarkTransfersDone: { onMarkTransfersDone?() },
                    onPlanMonth: { onPlanMonth?($0) ?? false }
                )
                savingsBoostCard
                EmergencyFundSection(viewModel: viewModel)
            }
            .padding(.horizontal, Spacing.md)
            .padding(.vertical, Spacing.sm)
        } else if viewModel.hasCompletedOnboarding {
            dashboardContent
        } else {
            emptyState
        }
    }

    @ViewBuilder
    var dashboardContent: some View {
        // Computed once per body. The summary is the month's saved plan when there is one; the
        // expense breakdown always follows today's expenses.
        let plan = viewModel.transferPlan
        let summary = viewModel.monthSummary(livePlan: plan)

        VStack(spacing: Spacing.md) {
            SummaryCard(
                income: summary.income,
                expenses: summary.expenses,
                savings: summary.savings,
                remainingMoney: summary.remainingMoney,
                remainingDestination: summary.remainingDestination,
                shortfall: summary.shortfall,
                status: summary.status,
                currency: viewModel.currency,
                onMarkTransfersDone: summary.hasPendingTransfers ? onMarkTransfersDone : nil,
                expensesChanged: summary.expensesChanged
            )

            savingsBoostCard
            EmergencyFundSection(viewModel: viewModel)

            AccountBalancesSection(
                accounts: viewModel.accounts,
                currency: viewModel.currency
            )

            ExpenseBreakdownCard(
                expenses: viewModel.expenses,
                totalExpenses: plan.totalExpenses,
                currency: viewModel.currency
            )
        }
        .padding(.horizontal, Spacing.md)
        .padding(.vertical, Spacing.sm)
    }

    @ViewBuilder
    var savingsBoostCard: some View {
        if let onTurnOffSavingsBoost, viewModel.savingsAllocation.isBoostActive {
            SavingsBoostCard(allocation: viewModel.savingsAllocation) {
                // Optimistic; the store refresh that follows the save confirms it.
                withAnimation(reduceMotion ? nil : SpringPreset.responsive) {
                    viewModel.savingsBoostEnabled = false
                }
                onTurnOffSavingsBoost()
            }
            .transition(.opacity.combined(with: .scale))
        }
    }

    var emptyState: some View {
        ContentUnavailableView {
            Label("No data yet".localized, systemImage: "chart.bar.doc.horizontal")
        } description: {
            Text("Complete onboarding to start tracking your finances".localized)
        }
    }
}

#Preview {
    let viewModel = DashboardViewModel()
    viewModel.userName = "Vlad"
    viewModel.monthlyIncome = 14303
    viewModel.currency = .ron
    viewModel.hasCompletedOnboarding = true
    viewModel.accounts = [
        DashboardAccount(
            id: UUID(),
            name: "BT",
            accountType: .primary,
            isPrimary: true,
            isPrimarySavings: false,
            emergencyMultiplier: nil,
            currentBalance: 5000
        ),
        DashboardAccount(
            id: UUID(),
            name: "Emergency",
            accountType: .emergency,
            isPrimary: false,
            isPrimarySavings: false,
            emergencyMultiplier: 3.0,
            emergencyHardCap: 40000,
            currentBalance: 37056
        ),
        DashboardAccount(
            id: UUID(),
            name: "Savings",
            accountType: .savings,
            isPrimary: false,
            isPrimarySavings: true,
            emergencyMultiplier: nil,
            currentBalance: 5200
        ),
        DashboardAccount(
            id: UUID(),
            name: "Personal",
            accountType: .personal,
            isPrimary: false,
            isPrimarySavings: false,
            emergencyMultiplier: nil,
            currentBalance: 1500
        )
    ]
    viewModel.expenses = [
        DashboardExpense(id: UUID(), name: "Auto", amount: 3600, icon: "car.fill", linkedAccountId: nil),
        DashboardExpense(id: UUID(), name: "Food", amount: 3000, icon: "cart.fill", linkedAccountId: nil),
        DashboardExpense(id: UUID(), name: "Subscriptions", amount: 605, icon: "creditcard.fill", linkedAccountId: nil)
    ]

    return ScrollView {
        DashboardView(viewModel: viewModel)
    }
}
