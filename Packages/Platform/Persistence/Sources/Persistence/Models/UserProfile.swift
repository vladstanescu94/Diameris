import Foundation
import SwiftData
import Domain

@Model
public final class UserProfile {
    public var name: String
    public var currencyCode: String
    public var createdAt: Date
    public var remainingMoneyDestinationRaw: String
    /// Payday is estimated as this working day of the month (1–10); nil when not set. Property
    /// defaults keep the migration lightweight.
    public var paydayWorkingDay: Int? = nil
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
        get { PaydaySettings(workingDay: paydayWorkingDay, reminderEnabled: paydayReminderEnabled) }
        set {
            paydayWorkingDay = PaydaySchedule.sanitizedWorkingDay(newValue.workingDay)
            paydayReminderEnabled = newValue.reminderEnabled
        }
    }
}
