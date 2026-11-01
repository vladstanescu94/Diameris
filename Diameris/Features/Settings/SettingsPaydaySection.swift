import SwiftUI
import DesignSystem
import Persistence

/// Payday day and the payday reminder. Permission is asked only when the reminder is turned
/// on; if the user refuses (now or earlier), the toggle turns back off and an alert explains
/// how to allow notifications. Saved with the rest of Settings.
struct SettingsPaydaySection: View {
    @Binding var payday: PaydaySettings

    @Environment(PaydayReminders.self) private var reminders
    @Environment(\.openURL) private var openURL

    @State private var isShowingDeniedAlert = false
    @State private var isDeniedInSystemSettings = false

    var body: some View {
        Section {
            Picker(String(localized: "Day of the Month", comment: "Settings picker label in the Payday section: the day the salary arrives"), selection: $payday.day) {
                Text(String(localized: "Not set", comment: "Payday picker option when no payday is chosen"))
                    .tag(Int?.none)
                ForEach(PaydaySchedule.validDays, id: \.self) { day in
                    Text(String(localized: "Day \(day)", comment: "Payday picker option; the day of the month"))
                        .tag(Int?.some(day))
                }
            }
            .pickerStyle(.menu)

            if payday.day != nil {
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
        .onChange(of: payday.day) { _, day in
            if day == nil {
                payday.reminderEnabled = false
            }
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
        if payday.reminderEnabled && isDeniedInSystemSettings {
            return String(
                localized: "Notifications for Diameris are turned off in the Settings app, so no reminder will appear.",
                comment: "Payday footer when the reminder is on but notifications are not allowed"
            )
        }
        if payday.reminderEnabled {
            let time = Calendar.current
                .date(bySettingHour: PaydayReminders.reminderHour, minute: 0, second: 0, of: .now)?
                .formatted(date: .omitted, time: .shortened) ?? ""
            return String(
                localized: "You'll get a reminder at \(time) on payday to plan the month's transfers.",
                comment: "Payday footer when the reminder is on; the time of day"
            )
        }
        return String(
            localized: "Used to estimate how much you can spend each day. In shorter months, payday is the last day of the month.",
            comment: "Payday footer explaining what the payday is used for"
        )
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
