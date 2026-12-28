import SwiftUI
import DesignSystem
import Utilities
import Domain

public struct NewMonthSheet: View {
    let currency: Currency
    private let usesPaydayDesign: Bool
    /// Saves the month; returns false when the save failed, which keeps the sheet open.
    let onComplete: (NewMonthCompletionData) -> Bool

    @Environment(\.dismiss) private var dismiss
    @State private var flow: NewMonthFlowModel
    @State private var isConfirmingPendingTransfers = false
    @State private var showSaveFailed = false
    @State private var isSaving = false

    public init(viewModel: DashboardViewModel, onComplete: @escaping (NewMonthCompletionData) -> Bool) {
        self.currency = viewModel.currency
        self.usesPaydayDesign = viewModel.usesPaydayDesign
        self.onComplete = onComplete
        self._flow = State(initialValue: NewMonthFlowModel(dashboard: viewModel))
    }

    public var body: some View {
        NavigationStack {
            content
                .navigationTitle(stepTitle)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        if flow.isFirstStep {
                            Button("Cancel".localized) {
                                dismiss()
                            }
                        } else {
                            Button("Back".localized, systemImage: "chevron.left", action: goBack)
                        }
                    }
                    // The decimal pad has no return key, and the salary step is too short to
                    // scroll the keyboard away.
                    ToolbarItemGroup(placement: .keyboard) {
                        Spacer()
                        Button(
                            String(localized: "Hide Keyboard", bundle: .module, comment: "Keyboard toolbar button in New Month that hides the number pad"),
                            systemImage: "keyboard.chevron.compact.down"
                        ) {
                            KeyboardHelper.dismiss()
                        }
                    }
                }
        }
        .presentationDetents([.large])
        .interactiveDismissDisabled(!flow.isFirstStep)
        .confirmationDialog(
            "Some transfers aren't ticked".localized,
            isPresented: $isConfirmingPendingTransfers,
            titleVisibility: .visible
        ) {
            Button("I made them all".localized) { save(transfersExecuted: true) }
            // Saving as pending would forget what was already sent.
            if flow.sentAmounts.isEmpty {
                Button("Save, I'll make them later".localized) { save(transfersExecuted: false) }
            }
            Button("Cancel".localized, role: .cancel) {}
        } message: {
            Text("Did you make every transfer in your banking app?".localized)
        }
        .alert("Couldn't Save".localized, isPresented: $showSaveFailed) {
            Button("OK".localized, role: .cancel) {}
        } message: {
            Text("Your month couldn't be saved. Your entries are still here, so please try again.".localized)
        }
    }

    private var stepTitle: String {
        guard !usesPaydayDesign else { return "New Month".localized }
        return String(
            localized: "Step \(flow.step.rawValue) of \(NewMonthFlowModel.Step.allCases.count)",
            bundle: .module
        )
    }
}

// MARK: - Content

private extension NewMonthSheet {
    @ViewBuilder
    var content: some View {
        if usesPaydayDesign {
            PaydayMonthPage(
                flow: flow,
                currency: currency,
                isSaving: isSaving,
                onToggleTransfer: toggleTransfer,
                onConfirm: confirm
            )
        } else {
            steps
        }
    }

    @ViewBuilder
    var steps: some View {
        switch flow.step {
        case .salaryEntry:
            SalaryEntryStep(
                income: $flow.income,
                suggestion: flow.incomeSuggestion,
                existingPlan: flow.start.existingPlan,
                currency: currency,
                canContinue: flow.canContinue,
                onUseSuggestion: flow.useSuggestedIncome,
                onContinue: advance
            )

        case .reconcileAccounts:
            ReconcileAccountsStep(
                flow: flow,
                currency: currency,
                onContinue: advance
            )

        case .transferPlan:
            let checklist = flow.checklist
            TransferPlanStep(
                transferPlan: flow.plan,
                checklist: checklist,
                completedTransfers: flow.completedTransfers(in: checklist),
                sentAmounts: flow.sentAmounts,
                savingsBoost: flow.offersSavingsBoost ? $flow.savingsBoostEnabled : nil,
                savingsAllocation: flow.savingsAllocation,
                currency: currency,
                isSaving: isSaving,
                onToggleTransfer: toggleTransfer,
                onConfirm: confirm
            )
        }
    }
}

// MARK: - Actions

private extension NewMonthSheet {
    func advance() {
        withAnimation(SpringPreset.responsive) {
            flow.advance()
        }
    }

    func goBack() {
        withAnimation(SpringPreset.responsive) {
            flow.goBack()
        }
    }

    func toggleTransfer(_ id: UUID) {
        withAnimation(SpringPreset.snappy) {
            flow.toggleTransfer(id)
        }
    }

    func confirm() {
        if flow.allTransfersTicked(in: flow.checklist) {
            save(transfersExecuted: true)
        } else {
            isConfirmingPendingTransfers = true
        }
    }

    func save(transfersExecuted: Bool) {
        guard !isSaving else { return }
        isSaving = true
        // Stays true after a successful save so a second tap during the dismiss does nothing.
        if onComplete(flow.completionData(transfersExecuted: transfersExecuted)) {
            dismiss()
        } else {
            isSaving = false
            showSaveFailed = true
        }
    }
}
