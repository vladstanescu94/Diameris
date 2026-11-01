import Foundation
import SwiftData
import Domain

@Model
public final class UserProfile {
    public var name: String
    public var currencyCode: String
    public var createdAt: Date
    public var remainingMoneyDestinationRaw: String
    /// 1–31; nil when no payday is set. Property defaults keep the migration lightweight.
    public var paydayDay: Int? = nil
    public var paydayReminderEnabled: Bool = false

    public init(
        name: String,
        currencyCode: String,
        remainingMoneyDestination: RemainingMoneyDestination = .primarySavings
    ) {
        self.name = name
        self.currencyCode = currencyCode
        self.createdAt = Date()
        self.remainingMoneyDestinationRaw = remainingMoneyDestination.rawValue
    }

    // MARK: - Computed Properties

    public var remainingMoneyDestination: RemainingMoneyDestination {
        get { RemainingMoneyDestination(rawValue: remainingMoneyDestinationRaw) ?? .primarySavings }
        set { remainingMoneyDestinationRaw = newValue.rawValue }
    }

    public var payday: PaydaySettings {
        get { PaydaySettings(day: paydayDay, reminderEnabled: paydayReminderEnabled) }
        set {
            paydayDay = PaydaySchedule.sanitizedDay(newValue.day)
            paydayReminderEnabled = newValue.reminderEnabled
        }
    }
}
