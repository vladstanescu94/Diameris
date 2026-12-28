import SwiftUI
import SwiftData
import os
import DesignSystem
import Dashboard
import Domain
import Persistence
import Utilities
import Expenses
import Insights
import Onboarding

struct MainTabView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(PaydayReminders.self) private var paydayReminders
    @AppStorage(AppStorageKeys.usesPaydayDesign) private var usesPaydayDesign = AppStorageKeys.usesPaydayDesignDefault
    @Query private var userProfiles: [UserProfile]
    @Query private var incomes: [Income]
    @Query(sort: \Account.sortOrder) private var accounts: [Account]
    @Query private var expenses: [Expense]
    @Query private var savingsAllocations: [SavingsAllocation]
    @Query private var customCategories: [CustomCategory]
    @Query(sort: \MonthlyRecord.month, order: .reverse) private var monthlyRecords: [MonthlyRecord]

    @State private var dashboardViewModel = DashboardViewModel()
    @State private var expensesViewModel = ExpensesViewModel()
    @State private var insightsViewModel = InsightsViewModel()
    @State private var dataObserver = DataObserver()
    @State private var showSettings = false

    #if DEBUG
    @State private var showDevTools = false
    #endif

    private var userProfile: UserProfile? { userProfiles.first }

    /// Every tab plans one month, so all of them read the income's monthly equivalent.
    private var monthlyIncome: Decimal { incomes.first?.monthlyAmount ?? 0 }

    var body: some View {
        TabView {
            Tab("Dashboard".localized, systemImage: "chart.pie.fill") {
                DashboardView(
                    viewModel: dashboardViewModel,
                    onSettingsTapped: { showSettings = true },
                    onDevToolsTapped: devToolsTappedHandler,
                    onTurnOffSavingsBoost: turnOffSavingsBoost,
                    onMarkTransfersDone: markTransfersDone,
                    onPlanMonth: handleNewMonthCompletion
                )
            }

            Tab("Expenses".localized, systemImage: "list.bullet.rectangle") {
                ExpenseListView(viewModel: expensesViewModel)
            }

            Tab("Insights".localized, systemImage: "lightbulb.max") {
                InsightsView(viewModel: insightsViewModel)
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        // The payday dashboard plans the month itself.
        .bottomAccessory(isEnabled: !usesPaydayDesign) {
            newMonthAccessoryButton
        }
        .sheet(isPresented: $dashboardViewModel.showNewMonthSheet) {
            NewMonthSheet(viewModel: dashboardViewModel) { completionData in
                handleNewMonthCompletion(completionData)
            }
        }
        .sheet(isPresented: $showSettings) {
            SettingsSheet()
        }
        #if DEBUG
        .sheet(isPresented: $showDevTools) {
            DevDebugView()
        }
        #endif
        .onChange(of: usesPaydayDesign, initial: true) { _, isOn in
            dashboardViewModel.usesPaydayDesign = isOn
        }
        .onAppear {
            setupDataObserver()
            refreshAllData()
            setupExpensesCallbacks()
        }
        .onDisappear {
            dataObserver.stopObserving()
        }
        .onChange(of: paydayReminders.openNewMonthRequested, initial: true) { _, requested in
            guard requested else { return }
            paydayReminders.openNewMonthRequested = false
            openNewMonthFromPaydayReminder()
        }
    }

    // MARK: - Tab Bar Accessory

    private var newMonthAccessoryButton: some View {
        Button {
            // Catches saves the DataObserver hasn't delivered yet.
            refreshAllData()
            dashboardViewModel.openNewMonthFlow()
        } label: {
            HStack {
                Image(systemName: "calendar.badge.plus")
                Text("New Month".localized)
            }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .disabled(!dashboardViewModel.hasCompletedOnboarding)
    }

    /// Opening the app from a payday reminder goes straight to New Month.
    private func openNewMonthFromPaydayReminder() {
        refreshAllData()
        guard dashboardViewModel.hasCompletedOnboarding, !showSettings else { return }
        dashboardViewModel.openNewMonthFlow()
    }

    private var devToolsTappedHandler: (() -> Void)? {
        #if DEBUG
        return { showDevTools = true }
        #else
        return nil
        #endif
    }

    // MARK: - Centralized Data Management

    private func setupDataObserver() {
        dataObserver.onDataChanged = { [self] in
            refreshAllData()
        }
        dataObserver.startObserving(modelContext: modelContext)
    }

    private func refreshAllData() {
        // Decoding every record's snapshot JSON is the costly part, so it happens once.
        let history = MonthlyHistory(monthlyRecords.map { $0.toEntry() })
        loadDashboardData(history: history)
        loadExpensesData()
        loadInsightsData(history: history)
    }

    private func loadDashboardData(history: MonthlyHistory) {
        guard let profile = userProfile else {
            dashboardViewModel.hasCompletedOnboarding = false
            return
        }
        dashboardViewModel.loadData(from: StoredDashboardData(
            profile: profile,
            monthlyIncome: monthlyIncome,
            accounts: accounts,
            expenses: expenses,
            allocation: savingsAllocations.first,
            monthlyHistory: history
        ))
        // A stored profile means onboarding finished, even if the name or income is empty.
        dashboardViewModel.hasCompletedOnboarding = true
    }

    // MARK: - Expenses Data Management

    private func loadExpensesData() {
        guard let profile = userProfile else { return }

        expensesViewModel.currency = Currency(rawValue: profile.currencyCode) ?? .ron
        expensesViewModel.monthlyIncome = monthlyIncome

        expensesViewModel.applyStoredCategories(customCategories.map { $0.toCategory() })

        expensesViewModel.expenses = expenses.map { expense in
            ExpenseDisplayItem(
                id: expense.id,
                name: expense.name,
                amount: expense.amount,
                frequency: expense.frequency,
                icon: expense.icon,
                categoryId: expense.categoryId,
                linkedAccountId: expense.linkedAccountId,
                isEnabled: expense.isEnabled,
                notes: expense.notes
            )
        }

        expensesViewModel.accounts = accounts.map { account in
            ExpenseAccount(
                id: account.id,
                name: account.name,
                accountType: account.accountType,
                isPrimary: account.isPrimary
            )
        }
    }

    // MARK: - Insights Data Management

    private func loadInsightsData(history: MonthlyHistory) {
        guard let profile = userProfile else {
            insightsViewModel.clear()
            return
        }
        insightsViewModel.load(InsightsInput(
            currency: Currency(rawValue: profile.currencyCode) ?? .ron,
            monthlyIncome: monthlyIncome,
            accounts: accounts.map { $0.toEntry() },
            expenses: expenses.map { $0.toEntry() },
            allocation: savingsAllocations.first?.toEntry() ?? SavingsAllocationEntry(),
            remainingDestination: profile.remainingMoneyDestination,
            history: history
        ))
    }

    /// The view model updates optimistically, so a failed write reloads from the store to drop
    /// the change that was never saved.
    private func setupExpensesCallbacks() {
        let context = modelContext
        @discardableResult
        func write(_ operation: String, _ change: (ModelContext) throws -> Void) -> Bool {
            do {
                try change(context)
                return true
            } catch {
                Logger.persistence.error("\(operation, privacy: .public) failed: \(error)")
                refreshAllData()
                return false
            }
        }

        expensesViewModel.onAddExpense = { input in
            // Store under the view model's id so the optimistic row and the stored row match.
            write("Add expense") { try $0.insertExpense(input.toEntry(id: input.id ?? UUID())) }
        }
        expensesViewModel.onUpdateExpense = { input in
            guard let id = input.id else { return }
            write("Update expense") { try $0.updateExpense(input.toEntry(id: id)) }
        }
        expensesViewModel.onDeleteExpense = { id in
            write("Delete expense") { try $0.deleteExpense(id: id) }
        }
        expensesViewModel.onToggleExpense = { id, enabled in
            write("Toggle expense") { try $0.setExpenseEnabled(id: id, isEnabled: enabled) }
        }
        expensesViewModel.onAddCategory = { [expensesViewModel] id, name, icon, colorHex in
            let saved = write("Add category") {
                try $0.insertCustomCategory(id: id, name: name, icon: icon, colorHex: colorHex)
            }
            if !saved { expensesViewModel.categorySaveFailed(id) }
        }
        expensesViewModel.onDeleteCategory = { id in
            write("Delete category") { try $0.deleteCustomCategory(id: id) }
        }
    }

    // MARK: - Savings Boost

    private func turnOffSavingsBoost() {
        do {
            try modelContext.setSavingsBoostEnabled(false)
        } catch {
            Logger.persistence.error("Turning off savings boost failed: \(error)")
            refreshAllData()
        }
    }

    // MARK: - Pending Transfers

    private func markTransfersDone() {
        do {
            try modelContext.markTransfersDone(inMonthOf: .now)
            HapticManager.success()
        } catch {
            Logger.persistence.error("Marking transfers done failed: \(error)")
            HapticManager.error()
            refreshAllData()
        }
    }

    // MARK: - New Month Flow Completion

    /// Returns false when the save failed, so the sheet stays open with the user's entries.
    private func handleNewMonthCompletion(_ data: NewMonthCompletionData) -> Bool {
        do {
            // DataObserver refreshes the dashboard after the save.
            try modelContext.applyNewMonth(data.record, savingsBoostEnabled: data.savingsBoostEnabled)
            dashboardViewModel.salaryDraft = 0
            HapticManager.success()
            // The month is planned now, so its payday reminder (if still ahead) is dropped.
            Task { [paydayReminders, modelContext] in await paydayReminders.reschedule(from: modelContext) }
            return true
        } catch {
            Logger.persistence.error("Saving new month failed: \(error)")
            HapticManager.error()
            return false
        }
    }
}

private extension View {
    /// iOS 26.0 can't hide the accessory, so it stays there.
    @ViewBuilder
    func bottomAccessory(isEnabled: Bool, @ViewBuilder content: () -> some View) -> some View {
        if #available(iOS 26.1, *) {
            tabViewBottomAccessory(isEnabled: isEnabled, content: content)
        } else {
            tabViewBottomAccessory(content: content)
        }
    }
}

private extension ExpenseInput {
    func toEntry(id: UUID) -> ExpenseEntry {
        ExpenseEntry(
            id: id,
            name: name,
            amount: amount,
            frequency: frequency,
            icon: icon,
            categoryId: categoryId,
            linkedAccountId: linkedAccountId,
            isEnabled: isEnabled,
            notes: notes
        )
    }
}

#Preview {
    MainTabView()
        .environment(PaydayReminders())
}
