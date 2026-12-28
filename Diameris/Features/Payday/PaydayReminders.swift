import Foundation
import Observation
import SwiftData
import UserNotifications
import os
import Persistence

/// Local reminders on the estimated payday (the Nth working day, which moves from month to
/// month), so a repeating calendar trigger can't express it: each of the next `scheduledCount`
/// estimated paydays gets its own one-off notification. Months already planned with New Month
/// are skipped, since the salary has arrived. Rescheduled whenever the app becomes active, the
/// payday settings change, a backup is imported, or New Month is saved.
@Observable
@MainActor
final class PaydayReminders: NSObject {
    enum Authorization {
        case allowed
        case denied
    }

    /// Set when the user opens the app from a payday notification; the Dashboard consumes it.
    var openNewMonthRequested = false

    /// About a year ahead, well under iOS's limit of 64 pending notifications per app.
    static let scheduledCount = 12
    static let reminderHour = 9
    nonisolated static let identifierPrefix = "payday-reminder-"

    @ObservationIgnored private let center: UNUserNotificationCenter
    /// The latest reschedule. Each one waits for the one before it, so a slow run can't remove
    /// or add requests in the middle of a newer one.
    @ObservationIgnored private var scheduling: Task<Void, Never>?

    init(center: UNUserNotificationCenter = .current()) {
        self.center = center
        super.init()
        // Set at launch so a tap that cold-launches the app is delivered.
        center.delegate = self
    }

    // MARK: - Authorization

    /// Asks only when the user hasn't decided yet; otherwise reports their earlier choice.
    func requestAuthorization() async -> Authorization {
        switch await center.notificationSettings().authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return .allowed
        case .denied:
            return .denied
        case .notDetermined:
            do {
                return try await center.requestAuthorization(options: [.alert, .sound]) ? .allowed : .denied
            } catch {
                Logger.notifications.error("Requesting notification permission failed: \(error)")
                return .denied
            }
        @unknown default:
            return .denied
        }
    }

    /// Whether notifications were turned off in the Settings app after the user allowed them.
    func isDeniedInSystemSettings() async -> Bool {
        await center.notificationSettings().authorizationStatus == .denied
    }

    // MARK: - Scheduling

    /// Reads the stored payday and planned months, and replaces every pending payday reminder.
    func reschedule(from context: ModelContext, now: Date = .now) async {
        do {
            var descriptor = FetchDescriptor<UserProfile>()
            descriptor.fetchLimit = 1
            let payday = try context.fetch(descriptor).first?.payday ?? PaydaySettings()
            await reschedule(for: payday, history: try context.monthlyHistory(), now: now)
        } catch {
            Logger.notifications.error("Reading the payday failed: \(error)")
        }
    }

    /// Overlapping calls run one after another and the older one stops early, so the pending
    /// reminders always end up matching the latest call.
    func reschedule(for payday: PaydaySettings, history: MonthlyHistory, now: Date = .now) async {
        let previous = scheduling
        previous?.cancel()
        let task = Task {
            await previous?.value
            guard !Task.isCancelled else { return }
            await replaceReminders(for: payday, history: history, now: now)
        }
        scheduling = task
        await task.value
    }

    private func replaceReminders(for payday: PaydaySettings, history: MonthlyHistory, now: Date) async {
        let pending = await center.pendingNotificationRequests()
            .map(\.identifier)
            .filter { $0.hasPrefix(Self.identifierPrefix) }
        center.removePendingNotificationRequests(withIdentifiers: pending)

        guard payday.reminderEnabled, let schedule = payday.schedule else { return }
        let status = await center.notificationSettings().authorizationStatus
        guard status == .authorized || status == .provisional else { return }

        let calendar = schedule.calendar
        let dates = schedule.reminderDates(after: now, count: Self.scheduledCount, hour: Self.reminderHour) { month in
            history.record(for: month, calendar: calendar) != nil
        }
        for date in dates {
            // A newer reschedule is waiting and will replace these anyway.
            guard !Task.isCancelled else { return }
            let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
            // One id per payday: adding it again replaces the request instead of duplicating it.
            let day = [components.year, components.month, components.day].map { String($0 ?? 0) }.joined(separator: "-")
            let request = UNNotificationRequest(
                identifier: Self.identifierPrefix + day,
                content: Self.content(),
                trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            )
            do {
                try await center.add(request)
            } catch {
                Logger.notifications.error("Scheduling a payday reminder failed: \(error)")
            }
        }
    }

    private static func content() -> UNNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Estimated Payday", comment: "Title of the payday reminder notification")
        content.body = String(
            localized: "Payday is probably today. Plan this month's transfers when it lands.",
            comment: "Body of the payday reminder notification; the payday is only an estimate"
        )
        content.sound = .default
        return content
    }
}

// MARK: - Notification Delegate

extension PaydayReminders: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        guard response.notification.request.identifier.hasPrefix(Self.identifierPrefix),
              response.actionIdentifier == UNNotificationDefaultActionIdentifier else { return }
        await MainActor.run {
            openNewMonthRequested = true
        }
    }

    /// Shows the reminder even when the app is open on payday morning.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}
