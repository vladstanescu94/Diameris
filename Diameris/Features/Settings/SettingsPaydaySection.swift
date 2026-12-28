import SwiftUI
import DesignSystem
import Persistence

/// The estimated payday (the Nth working day of the month) and its reminder. Permission is asked
/// only when the reminder is turned on; if the user refuses (now or earlier), the toggle turns
/// back off and an alert explains how to allow notifications. Saved with the rest of Settings.
struct SettingsPaydaySection: View {
    @Binding var payday: PaydaySettings

    @Environment(PaydayReminders.self) private var reminders
    @Environment(\.openURL) private var openURL

    @State private var isShowingDeniedAlert = false
    @State private var isDeniedInSystemSettings = false

    var body: some View {
        Section {
            Toggle(
                String(localized: "Estimate My Payday", comment: "Settings toggle that turns the estimated payday on"),
                isOn: $payday.isSet
            )
            .tint(DiamerisColors.accentPrimary)

            if payday.isSet {
                Stepper(value: $payday.workingDayOrDefault, in: PaydaySchedule.workingDays) {
                    Text(Self.workingDayLabel(payday.workingDayOrDefault))
                }

                Toggle(
                    String(localized: "Remind Me on Payday", comment: "Settings toggle for the payday notification"),
                    isOn: $payday.reminderEnabled
                )
                .tint(DiamerisColors.accentPrimary)
            }
        } header: {
            Text(String(localized: "Payday", comment: "Settings section header: the day of the month the salary arrives"))
        } footer: {
            Text(footer)
        }
        .onChange(of: payday.reminderEnabled) { _, isEnabled in
            guard isEnabled else { return }
            Task { await confirmPermission() }
        }
        .task {
            isDeniedInSystemSettings = await reminders.isDeniedInSystemSettings()
        }
        .alert(
            String(localized: "Notifications Are Off", comment: "Alert title when notification permission is denied"),
            isPresented: $isShowingDeniedAlert
        ) {
            Button(String(localized: "Open Settings", comment: "Button that opens the app's notification settings")) {
                if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                    openURL(url)
                }
            }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(String(
                localized: "To get a reminder on payday, allow notifications for Diameris in the Settings app.",
                comment: "Alert message when notification permission is denied"
            ))
        }
    }

    private var footer: String {
        guard let schedule = payday.schedule else {
            return String(
                localized: "Diameris estimates payday as a working day of the month and uses it to estimate how much you can spend each day.",
                comment: "Payday footer when no payday is set"
            )
        }
        let next = schedule.nextPayday(onOrAfter: .now)
            .formatted(.dateTime.weekday(.abbreviated).day().month(.wide))
        var lines = [String(
            localized: "Next estimated payday: \(next). Weekends and Romanian public holidays are skipped, and pay can still come a day early or late.",
            comment: "Payday footer; the argument is a short date like Fri, 6 Nov"
        )]

        if payday.reminderEnabled && isDeniedInSystemSettings {
            lines.append(String(
                localized: "Notifications for Diameris are turned off in the Settings app, so no reminder will appear.",
                comment: "Payday footer when the reminder is on but notifications are not allowed"
            ))
        } else if payday.reminderEnabled {
            let time = Calendar.current
                .date(bySettingHour: PaydayReminders.reminderHour, minute: 0, second: 0, of: .now)?
                .formatted(date: .omitted, time: .shortened) ?? ""
            lines.append(String(
                localized: "You'll get a reminder at \(time) on the estimated payday, unless the month is already planned.",
                comment: "Payday footer when the reminder is on; the argument is a time of day"
            ))
        }
        return lines.joined(separator: "\n\n")
    }

    /// One full sentence per value: Foundation's Romanian ordinal is "5a", but written Romanian
    /// needs "a 5-a" (and "prima" for 1), which only translators can supply.
    private static func workingDayLabel(_ workingDay: Int) -> String {
        switch workingDay {
        case 1: String(localized: "Payday: 1st working day of the month", comment: "Settings stepper value")
        case 2: String(localized: "Payday: 2nd working day of the month", comment: "Settings stepper value")
        case 3: String(localized: "Payday: 3rd working day of the month", comment: "Settings stepper value")
        case 4: String(localized: "Payday: 4th working day of the month", comment: "Settings stepper value")
        case 5: String(localized: "Payday: 5th working day of the month", comment: "Settings stepper value")
        case 6: String(localized: "Payday: 6th working day of the month", comment: "Settings stepper value")
        case 7: String(localized: "Payday: 7th working day of the month", comment: "Settings stepper value")
        case 8: String(localized: "Payday: 8th working day of the month", comment: "Settings stepper value")
        case 9: String(localized: "Payday: 9th working day of the month", comment: "Settings stepper value")
        default: String(localized: "Payday: 10th working day of the month", comment: "Settings stepper value")
        }
    }

    private func confirmPermission() async {
        switch await reminders.requestAuthorization() {
        case .allowed:
            isDeniedInSystemSettings = false
        case .denied:
            payday.reminderEnabled = false
            isShowingDeniedAlert = true
        }
    }
}
