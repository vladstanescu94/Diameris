# Payday

The user has no fixed payday: the salary usually arrives on the **5th working day of the month**
and can shift. Diameris estimates it as the **Nth working day** (N = 1…10, default 5) and uses the
estimate for a local reminder to run New Month. Pay landing a day early or late never breaks
anything: New Month is what records that the salary arrived.

The daily "safe to spend" figure that also used it was removed on 2026-12-28: spending isn't
tracked, so the number wasn't true.

---

## Stored values

| Where | Field | Meaning |
|---|---|---|
| `UserProfile` (Persistence) | `paydayWorkingDay: Int?` (default `nil`) | 1–10; `nil` = not set |
| `UserProfile` (Persistence) | `paydayReminderEnabled: Bool` (default `false`) | Send the payday reminder |
| Domain | `PaydaySettings(workingDay:reminderEnabled:)` | The pair as one value; `UserProfile.payday` reads and writes it |
| Backup | `profile.paydayWorkingDay`, `profile.paydayReminderEnabled` | Optional in the file, see [Backup-and-Recovery.md](./Backup-and-Recovery.md) |

Both properties have property-level defaults, so existing stores migrate lightly. A value outside
1–10 is stored as `nil` (`PaydaySchedule.sanitizedWorkingDay`). `PaydaySettings.isSet = true` starts
at the 5th; `false` also turns the reminder off. `saveSettings(…, payday:)` writes them (`nil` leaves
them unchanged). Re-running onboarding keeps them, since onboarding doesn't ask for a payday.

## Working days and holidays (`Domain/Entities/PublicHolidays.swift`)

A working day is Monday–Friday and not a public holiday. `PublicHolidays.romania` lists Romania's
non-working public holidays (Codul muncii, art. 139); update it there when the law changes:

| Kind | Days |
|---|---|
| Fixed | 1 and 2 January; 6 and 7 January (Bobotează, Sfântul Ioan, **from 2024**, `sinceYear`); 24 January; 1 May; 1 June; 15 August; 30 November; 1 December; 25 and 26 December |
| From Orthodox Easter | Good Friday (−2), Easter Sunday (0), Easter Monday (+1), Rusalii / Pentecost (+49), the Monday after it (+50) |

`OrthodoxEaster.sunday(in:)` uses Meeus's Julian algorithm and shifts the result to the Gregorian
calendar (`year/100 − year/400 − 2` days, 13 in 1900–2099): 2025-04-20, 2026-04-12, 2027-05-02.
`CalendarDay` does the day arithmetic in UTC, so daylight-saving changes can't move a holiday.

## Estimated payday (`Domain/Entities/PaydaySchedule.swift`)

`PaydaySchedule(workingDay:holidays:calendar:)`. Every date returned is the start of a day.

| Function | Rule |
|---|---|
| `payday(inMonthOf:)` | The Nth working day of the month. Examples (N = 5): January 2026 → **13 Jan** (1, 2, 6, 7 Jan are holidays); May 2026 → **8 May**; November 2026 → 6 Nov; December 2026 → 8 Dec. N = 8 in April 2026 → 14 Apr (Good Friday and Easter Monday skipped) |
| `nextPayday(onOrAfter:)` | This month's estimate if it is today or later, else next month's (Settings footer) |
| `reminderDates(after:count:hour:skippingMonth:)` | The next `count` estimated paydays at `hour`:00 still ahead, skipping months the closure says are planned |

## Payday reminder (`Diameris/Features/Payday/PaydayReminders.swift`)

App target only (UserNotifications). One `PaydayReminders` object is created in `DiamerisApp`, set
as the `UNUserNotificationCenter` delegate at launch, and put in the environment.

- **Permission** is requested only when the user turns "Remind Me on Payday" on. If it is refused
  (now or earlier), the toggle turns back off and an alert explains how to allow notifications, with
  an Open Settings button (`UIApplication.openNotificationSettingsURLString`). If notifications are
  later turned off in the Settings app, the footer says so.
- **Scheduling:** the estimated payday moves every month, so a repeating trigger can't express it.
  The next 12 estimated paydays at 09:00 local each get a one-off `UNCalendarNotificationTrigger`
  (ids `payday-reminder-YYYY-M-D`, so re-adding one replaces it). **Months already planned are
  skipped** (the salary arrived). Every reschedule first removes all pending `payday-reminder-`
  requests, then adds new ones only if the reminder is on, a payday is set and notifications are
  authorised. Overlapping reschedules (e.g. Settings › Save while the app becomes active) run one
  after another: each waits for the previous one, which is cancelled and stops adding, so the
  pending reminders always match the latest call.
- **When:** each time the app becomes active (after onboarding), after Settings › Save, after a
  backup import, and after New Month is saved (so this month's reminder is dropped once planned).
- **Content:** "Estimated Payday" / "Payday is probably today. Plan this month's transfers when it
  lands." Shown as a banner even if the app is open.
- **Tap:** sets `openNewMonthRequested`; `MainTabView` refreshes the data and opens the New Month
  sheet (unless Settings is open or onboarding isn't done).

## Settings

See [MVP/11-Settings.md](./MVP/11-Settings.md#1b-payday-as-built-2026-11-01): "Estimate My Payday"
toggle, a stepper "Payday: 5th working day of the month" (1–10), the reminder toggle, and a footer
with the next estimated payday ("Next estimated payday: Fri, November 6.") and the estimate caveat.

## Tests

| Suite | Covers |
|---|---|
| Domain `PublicHolidaysTests` | Orthodox Easter 2023–2028, the 2026 holiday set, 6/7 January only from 2024, Rusalii in June, day arithmetic |
| Domain `PaydayScheduleTests` | Settings (1–10, default 5, off clears the reminder), Nth working day in real months (Jan/May/Nov/Dec 2026, April with Easter, Jan 2027), no-holiday comparison, next payday, reminder dates (planned month skipped, today before/after 09:00, a year) |
| Persistence `ModelContextWritesTests` | `saveSettings` stores/keeps the payday, invalid values stored as `nil`, onboarding re-run keeps the payday |
