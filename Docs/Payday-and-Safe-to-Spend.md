# Payday and Safe to Spend

The user sets the day their salary arrives. Diameris uses it for two things: a local "Payday!"
reminder to run New Month, and a Dashboard estimate of how much can be spent per day until the
next payday. Both are estimates for planning: the app doesn't track day-to-day spending.

---

## Stored values

| Where | Field | Meaning |
|---|---|---|
| `UserProfile` (Persistence) | `paydayDay: Int?` (default `nil`) | 1–31; `nil` = not set |
| `UserProfile` (Persistence) | `paydayReminderEnabled: Bool` (default `false`) | Send the payday reminder |
| Domain | `PaydaySettings(day:reminderEnabled:)` | The pair as one value; `UserProfile.payday` reads and writes it |
| Backup | `profile.paydayDay`, `profile.paydayReminderEnabled` | Optional in the file, see [Backup-and-Recovery.md](./Backup-and-Recovery.md) |

Both properties have property-level defaults, so existing stores migrate lightly. A day outside 1–31
is stored as `nil` (`PaydaySchedule.sanitizedDay`). `saveSettings(…, payday:)` writes them (`nil`
leaves them unchanged). Re-running onboarding keeps them, since onboarding doesn't ask for a payday.

## Date rules (`Domain/Entities/PaydaySchedule.swift`)

`PaydaySchedule(day:calendar:)` does all the date math. Every date is the start of a day in the
given calendar.

| Function | Rule |
|---|---|
| `payday(inMonthOf:)` | `min(day, daysInMonth)`: payday 31 is 30 November, 28/29 February |
| `nextPayday(after:)` | The first payday **after** the day containing the date. On payday itself, next month's |
| `daysLeft(from:)` | Calendar days from today up to (not including) the next payday, today counted: 1 the day before payday, a whole month on payday. Never 0. Counted in calendar days, so DST changes don't matter |
| `reminderDates(after:count:hour:)` | The next `count` paydays at `hour`:00 that are still ahead. Today's payday is included until its reminder time passes |

Example, payday 10: on 3 November → next payday 10 November, 7 days left (3rd–9th). On 10 November →
next payday 10 December, 30 days left.

## Safe to spend (`Domain/UseCases/SpendingAllowance.swift`)

### What is spendable

Spendable money is the month's **remaining money** (income − expenses − savings allocations), but
only if it goes to day-to-day spending:

| Remaining-money destination (resolved) | Where the money goes (`BalanceReconciler`) | Spendable? |
|---|---|---|
| `.personal` | The personal account, "for flexible spending" | Yes |
| `.primary` | Stays in primary, on top of the bills float | Yes |
| `.primarySavings` | The primary savings account | **No** |
| A destination no account fills | Stays in primary (reported as unallocated) | Yes, same as `.primary` |

The destination is resolved with `[AccountEntry].resolvedRemainingDestination(_:)`, the same rule
Settings and `saveSettings` use. Money moved for linked expenses (e.g. groceries to Joint) pays bills
and never counts. Negative or zero remaining money means 0.

### Which plan

`SpendingAllowance.estimate(history:livePlan:accounts:paydayDay:now:calendar:)`:

1. This calendar month's New Month record (`MonthlyHistory.record(for: now)`) → its `remainingMoney`
   and `remainingDestination` (a record from before destinations were stored falls back to the live
   plan's destination). `isFromRecordedPlan == true`.
2. Otherwise today's live `TransferCalculator` plan.

Same rule as the Monthly Summary card ([Monthly-History.md](./Monthly-History.md#dashboard-recorded-vs-live-plan)).

### Per day

```
perDay = floor(spendable / daysLeft)        // whole currency units, rounded down
```

Rounded down so the estimate never overstates. No payday set → `untilPayday == nil` and only the
monthly amount is shown. Because spending isn't tracked, the per-day figure assumes the whole amount
is still there; it grows as payday approaches. A pace-based variant (spendable ÷ cycle length) would
stay constant, if that reads better in practice.

## Dashboard card (`Dashboard/Components/SafeToSpendCard.swift`)

First card on the Dashboard. A tinted content card (`accentSecondary` at `Opacity.faint`), not glass.

| State | Headline | Detail |
|---|---|---|
| Payday set, money to spend | "≈ 85 RON/day until payday" | "12 days left · 1.020 RON free this month" |
| Payday set, remaining goes to savings | "Your leftover money goes to savings" | "12 days left" |
| Payday set, nothing left | "Nothing left to spend this month" | "12 days left" |
| No payday | "≈ 1.020 RON free this month" (or one of the two messages above) | "Set your payday to see how much you can spend each day" — the card is a button that opens Settings |

VoiceOver reads it as one element and says "About … a day until payday" instead of "≈". At
accessibility text sizes the icon moves above the text. "%lld days left" has plural variants (en
one/other, ro one/few/other).

Data path: `UserProfile.payday.day` → `StoredDashboardData.paydayDay` →
`DashboardDataProvider.paydayDay` (default `nil`) → `DashboardViewModel.paydayDay` →
`spendingAllowance(livePlan:now:calendar:)`, which delegates to Domain.

## Payday reminder (`Diameris/Features/Payday/PaydayReminders.swift`)

App target only (UserNotifications). One `PaydayReminders` object is created in `DiamerisApp`, set
as the `UNUserNotificationCenter` delegate at launch, and put in the environment.

- **Permission** is requested only when the user turns "Remind Me on Payday" on. If it is refused
  (now or earlier), the toggle turns back off and an alert explains how to allow notifications, with
  an Open Settings button (`UIApplication.openNotificationSettingsURLString`). If notifications are
  later turned off in the Settings app, the footer says so.
- **Scheduling:** a repeating calendar trigger for day 31 would skip every shorter month, so the next
  12 paydays (clamped, 09:00 local) each get a one-off `UNCalendarNotificationTrigger`. Ids are
  `payday-reminder-YYYY-M-D`, so re-adding one replaces it. Every reschedule first removes all pending
  `payday-reminder-` requests, then adds the new ones only if the reminder is on, a payday is set and
  notifications are authorised.
- **When:** each time the app becomes active (after onboarding), after Settings › Save, and after a
  backup import. Opening the app at least once a year keeps reminders queued.
- **Content:** "Payday!" / "Open Diameris to plan this month's transfers." Shown as a banner even if
  the app is open.
- **Tap:** sets `openNewMonthRequested`; `MainTabView` refreshes the data and opens the New Month
  sheet (unless Settings is open or onboarding isn't done).

## Tests

| Suite | Covers |
|---|---|
| Domain `PaydayScheduleTests` | Valid days, clamping (30/31 → Feb, Nov), next payday, days left (payday today, day before, DST), reminder dates (today before/after 9:00, year rollover) |
| Domain `SpendingAllowanceTests` | Spendable by destination, savings with no savings account, zero/negative, linked expenses excluded, per day (rounding down, payday today, payday 31 in November), no payday, recorded vs live plan |
| Dashboard `SpendingAllowanceCardTests` | View model feeds Domain the right plan and payday; card wording |
| Persistence `ModelContextWritesTests` | `saveSettings` stores/keeps the payday, invalid days stored as `nil`, onboarding re-run keeps the payday |
