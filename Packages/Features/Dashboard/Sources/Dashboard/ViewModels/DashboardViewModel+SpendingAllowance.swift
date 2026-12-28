import Foundation
import Domain

extension DashboardViewModel {
    /// Free money this month and per day until payday; the rules live in Domain's `SpendingAllowance`.
    /// - Parameter livePlan: `transferPlan`, when the caller already computed it.
    public func spendingAllowance(
        livePlan: TransferPlan? = nil,
        now: Date = .now,
        calendar: Calendar = .current
    ) -> SpendingAllowance {
        SpendingAllowance.estimate(
            history: monthlyHistory,
            livePlan: livePlan ?? transferPlan,
            accounts: makeAccountEntries(),
            paydayWorkingDay: paydayWorkingDay,
            now: now,
            calendar: calendar
        )
    }
}
