# Payday and Safe to Spend

The user has no fixed payday: the salary usually arrives on the **5th working day of the month**
and can shift. Diameris estimates it as the **Nth working day** (N = 1…10, default 5) and uses the
estimate for two things: a local reminder to run New Month, and a Dashboard estimate of how much can
be spent per day until the next payday. Everything about it is an estimate ("estimated", "≈"), and
pay landing a day early or late never breaks anything: New Month is what records that the salary
arrived.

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
| `status(on:monthIsPlanned:)` | See the pay cycle below |
| `daysLeft(from:until:)` | Calendar days from today up to (not including) the payday, today counted; never 0; DST-safe |
| `reminderDates(after:count:hour:skippingMonth:)` | The next `count` estimated paydays at `hour`:00 still ahead, skipping months the closure says are planned |

### Pay cycle

"Planned" means this calendar month has a New Month record (`MonthlyHistory.record(for:)`).

| This month | `status` | Meaning |
|---|---|---|
| Planned | `.upcoming(next month's payday)` | The salary arrived (even if earlier than estimated) |
| Not planned, estimate still ahead | `.upcoming(this month's payday)` | Waiting for this month's salary |
| Not planned, estimate today or past | `.mayHaveLanded(this month's payday)` | The salary has probably arrived; plan the month |

The cycle starts on the plan's date (`plannedAt`) and ends on the estimated next payday. Before this
month's estimated payday in an unplanned month, the money being spent is last month's, so the cycle
is last month's plan up to this month's payday (see Which plan below).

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

`SpendingAllowance.estimate(history:livePlan:accounts:paydayWorkingDay:holidays:now:calendar:)`:

| Situation | Money spread | Cycle |
|---|---|---|
| This month has a record | The record (`MonthlyHistory.plan(for:livePlan:)`, same rule as the Monthly Summary card, [Monthly-History.md](./Monthly-History.md#dashboard-recorded-vs-live-plan)) | `plannedAt` → next month's payday |
| Not planned, this month's payday still ahead, last month has a record | Last month's record (`record(forMonthBefore:)`) | Its `plannedAt` → this month's payday |
| Not planned, this month's payday still ahead, no record for last month | Nothing: `.waitingForPayday` | — |
| Not planned, payday today or past | Today's live plan, no per-day figure: `.paydayMayHaveLanded` | — |
| No payday set | This month's record, else today's live plan: `.noPayday` | — |

Why: before payday, this month's live plan is the *next* salary's money. Dividing it by the few
days left until payday overstated the daily figure about tenfold (on 3 November, a whole month's
free money over 3 days). The lower-level `estimate(remainingMoney:destination:accounts:monthPlannedAt:…)`
is for this month's money: with `monthPlannedAt == nil` and payday ahead it returns
`.waitingForPayday`.

### Result

`timing` is one of:

| `timing` | When |
|---|---|
| `.noPayday` | No payday set |
| `.untilPayday(cycleStart, nextPayday, daysLeft, perDay)` | `perDay = floor(spendable / daysLeft)`, whole currency units rounded down so it never overstates |
| `.paydayMayHaveLanded(estimatedPayday)` | Estimated payday passed in an unplanned month: no per-day figure |
| `.waitingForPayday(estimatedPayday)` | This month's payday still ahead and no record for last month: no per-day figure until payday |

Spending isn't tracked, so `perDay` assumes the whole amount is still there; it grows as payday
approaches.

## Dashboard card (`Dashboard/Components/SafeToSpendCard.swift`)

First card on the Dashboard. A tinted content card (`accentSecondary` at `Opacity.faint`), not glass.

| State | Headline | Detail | Tap |
|---|---|---|---|
| Until payday, money to spend | "≈ 85 RON/day until payday" | "≈ 12 days left · 1.020 RON free this month" | — |
| Until payday, remaining goes to savings | "Your leftover money goes to savings" | "≈ 12 days left" | — |
| Until payday, nothing left | "Nothing left to spend this month" | "≈ 12 days left" | — |
| Payday may have landed | "Payday may have landed: plan this month" | "Estimated payday: Fri, 6 Nov" | Opens New Month (`openNewMonthFlow`) |
| Waiting for payday | "Your daily estimate starts on payday" | "Estimated payday: Fri, 6 Nov" | — |
| No payday | "≈ 1.020 RON free this month" (or one of the messages above) | "Set your payday to see how much you can spend each day" | Opens Settings |

VoiceOver reads it as one element and says "About … a day until payday" instead of "≈". At
accessibility text sizes the icon moves above the text. "≈ %lld days left" and "%lld days left" have
plural variants (en one/other, ro one/few/other).

Data path: `UserProfile.payday.workingDay` → `StoredDashboardData.paydayWorkingDay` →
`DashboardDataProvider.paydayWorkingDay` (default `nil`) → `DashboardViewModel.paydayWorkingDay` →
`spendingAllowance(livePlan:now:calendar:)`, which delegates to Domain.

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
| Domain `PaydayScheduleTests` | Settings (1–10, default 5, off clears the reminder), Nth working day in real months (Jan/May/Nov/Dec 2026, April with Easter, Jan 2027), no-holiday comparison, cycle status (before/on/after payday, planned early), days left (DST), next payday, reminder dates (planned month skipped, today before/after 09:00, a year) |
| Domain `SpendingAllowanceTests` | Spendable by destination, savings with no savings account, zero/negative, linked expenses excluded, per day (rounding down), planned cycle to next month, payday may have landed, no payday, recorded vs live plan, before payday (last month's plan, waiting for payday without one, older records ignored) |
| Dashboard `SpendingAllowanceCardTests` | View model feeds Domain the plan and payday; card wording for every state |
| Persistence `ModelContextWritesTests` | `saveSettings` stores/keeps the payday, invalid values stored as `nil`, onboarding re-run keeps the payday |
