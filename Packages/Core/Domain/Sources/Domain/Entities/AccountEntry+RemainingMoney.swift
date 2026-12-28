import Foundation

extension Array where Element == AccountEntry {
    /// The account that receives remaining money for `destination`. Nil for `.primary` (the money
    /// stays where the salary landed) and when no account fills the destination's role, in which
    /// case the money also stays in primary.
    public func remainingMoneyAccount(for destination: RemainingMoneyDestination) -> AccountEntry? {
        switch destination {
        case .primarySavings: savingsDestination
        case .personal: first { $0.accountType == .personal }
        case .primary: nil
        }
    }
}
