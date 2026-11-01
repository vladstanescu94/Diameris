import Foundation
import Observation
import Domain
import Utilities

/// The Insights tab's numbers, computed once per data load (not per view update).
@MainActor
@Observable
public final class InsightsViewModel {
    /// False until data arrives, and while onboarding hasn't been completed.
    public private(set) var hasData = false
    public private(set) var currency: Currency = .ron
    public private(set) var standing: FinancialStanding?
    /// The month the emergency fund's next contribution lands in.
    public private(set) var nextContributionMonth: Date = .now
    public private(set) var bills = UpcomingBills(expenses: [], accounts: [], now: .now)
    public private(set) var trend = HistoryTrend(history: MonthlyHistory())

    public let whatIf = WhatIfModel()

    public init() {}

    public func load(_ input: InsightsInput, now: Date = .now, calendar: Calendar = .current) {
        currency = input.currency
        standing = FinancialStanding(
            income: input.monthlyIncome,
            expenses: input.expenses,
            allocation: input.allocation,
            accounts: input.accounts,
            remainingDestination: input.remainingDestination
        )
        nextContributionMonth = input.history.nextUnplannedMonth(after: now, calendar: calendar)
        bills = UpcomingBills(expenses: input.expenses, accounts: input.accounts, now: now, calendar: calendar)
        trend = HistoryTrend(history: input.history)
        whatIf.load(input, nextContributionMonth: nextContributionMonth)
        hasData = true
    }

    /// Onboarding was reset or never finished: nothing to analyse.
    public func clear() {
        hasData = false
    }
}
