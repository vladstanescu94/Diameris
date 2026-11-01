import SwiftUI
import DesignSystem
import Domain
import Utilities

/// The Insights tab: where you stand, upcoming bills, a what-if sandbox and history.
public struct InsightsView: View {
    let viewModel: InsightsViewModel

    public init(viewModel: InsightsViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        NavigationStack {
            Group {
                if viewModel.hasData {
                    InsightsContent(viewModel: viewModel)
                } else {
                    ContentUnavailableView {
                        Label {
                            Text("No insights yet", bundle: .module, comment: "Insights empty state title before onboarding")
                        } icon: {
                            Image(systemName: "lightbulb.max")
                        }
                    } description: {
                        Text("Finish setting up Diameris to see where you stand.", bundle: .module, comment: "Insights empty state description before onboarding")
                    }
                }
            }
            .navigationTitle(Text("Insights", bundle: .module, comment: "Insights tab title"))
        }
    }
}

// MARK: - Content

private struct InsightsContent: View {
    let viewModel: InsightsViewModel

    var body: some View {
        ScrollView {
            VStack(spacing: Spacing.md) {
                if let standing = viewModel.standing {
                    StandingCard(
                        standing: standing,
                        nextContributionMonth: viewModel.nextContributionMonth,
                        currency: viewModel.currency
                    )
                }
                UpcomingBillsCard(bills: viewModel.bills, currency: viewModel.currency)
                WhatIfCard(model: viewModel.whatIf)
                HistoryCard(trend: viewModel.trend, currency: viewModel.currency)
            }
            .padding(.horizontal, Spacing.md)
            .padding(.bottom, Spacing.lg)
        }
        .scrollIndicators(.hidden)
    }
}

// MARK: - What-if Entry

private struct WhatIfCard: View {
    let model: WhatIfModel

    var body: some View {
        InsightCard(
            title: Text("What if…", bundle: .module, comment: "Insights card title: the what-if sandbox"),
            systemImage: "slider.horizontal.3"
        ) {
            Text("Try a raise, a new bill or a different savings rate and see how your month and your emergency fund change. Nothing is saved.", bundle: .module, comment: "Insights what-if card description")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            NavigationLink {
                WhatIfView(model: model)
            } label: {
                Text("Open sandbox", bundle: .module, comment: "Insights button that opens the what-if sandbox")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
            .controlSize(.large)
        }
    }
}

// MARK: - Preview

#Preview("Insights") {
    let viewModel = InsightsViewModel()
    let primary = AccountEntry(name: "ING", accountType: .primary, isPrimary: true, currentBalance: 3000)
    let savings = AccountEntry(name: "Savings", accountType: .savings, isPrimarySavings: true, currentBalance: 9000)
    let emergency = AccountEntry(name: "Emergency", accountType: .emergency, emergencyMultiplier: 3, currentBalance: 20000)
    viewModel.load(InsightsInput(
        currency: .ron,
        monthlyIncome: 14000,
        accounts: [primary, emergency, savings],
        expenses: [
            ExpenseEntry(name: "Rent", amount: 4000, icon: "house"),
            ExpenseEntry(name: "Groceries", amount: 2000, icon: "cart"),
            ExpenseEntry(name: "Car insurance", amount: 1800, frequency: .annual, icon: "car", linkedAccountId: savings.id, dueMonth: 3),
            ExpenseEntry(name: "Property tax", amount: 600, frequency: .annual, icon: "building.columns", dueMonth: 5),
        ],
        allocation: SavingsAllocationEntry(),
        remainingDestination: .personal,
        history: MonthlyHistory()
    ))
    return InsightsView(viewModel: viewModel)
}
