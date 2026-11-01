# Insights

The third tab. It reads the user's data and explains it: how long savings would last, when the
emergency fund fills up, which annual bills are coming, what would change under a different
salary or savings rate, and how past months went. It never writes anything.

Diameris is an estimation tool, so Insights shows whole-unit amounts (`AmountFormatter`), one
decimal for months of runway, and month-level dates.

---

## Architecture

| Piece | Where | What |
|---|---|---|
| `FinancialStanding` | Domain `UseCases/FinancialStanding.swift` | Runway + emergency outlook |
| `EmergencyFundOutlook` | Domain `UseCases/EmergencyFundOutlook.swift` | Months until the emergency fund reaches its target; `MonthlyHistory.nextUnplannedMonth(after:)` |
| `UpcomingBills` / `UpcomingBill` | Domain `UseCases/UpcomingBills.swift` | Annual bills by next due month |
| `WhatIfScenario` / `WhatIfBaseline` / `WhatIfOutcome` | Domain `UseCases/WhatIf.swift` | Sandbox maths |
| `HistoryTrend` | Domain `UseCases/HistoryTrend.swift` | Recorded months as a series, averages |
| `InsightsInput` | `Packages/Features/Insights` | Plain values the app target maps from storage |
| `InsightsViewModel` | Insights | Computes everything once per data load |
| `WhatIfModel` | Insights | Scenario state; recomputes the "after" outcome on every change |
| `InsightsView`, `StandingCard`, `UpcomingBillsCard`, `HistoryCard`, `WhatIfView` | Insights | UI |

**Data in.** `MainTabView.loadInsightsData()` runs with the other loaders in `refreshAllData()`
(so `DataObserver` saves refresh it) and builds `InsightsInput` from `@Query` results:
`Account.toEntry()`, **all** `Expense.toEntry()` (Domain skips switched-off ones),
`SavingsAllocation.toEntry()` (default `SavingsAllocationEntry()` if missing),
`UserProfile.remainingMoneyDestination`, `Income.monthlyAmount`, and
`MonthlyHistory(monthlyRecords.map { $0.toEntry() })`. Without a `UserProfile` the view model is
cleared and the tab shows "No insights yet".

All maths is Domain and reuses existing rules: `TransferCalculator` for every plan,
`AccountEntry.emergencyTarget` for the target, `ExpenseEntry.annualDueMonth` / `annualAmount` /
`totalMonthly` for expenses. Nothing reimplements allocation.

---

## 1. Where you stand

- **Cushion** = Σ max(0, balance) of `.emergency` and `.savings` accounts (primary, personal, joint
  and other don't count).
- **Runway (months)** = cushion ÷ monthly expenses (`expenses.totalMonthly`, enabled only, annual
  ÷ 12). Nil without expenses ("Add your expenses…"); a zero cushion gets its own message.
- **Emergency fund outlook** (`EmergencyFundOutlook(plan:accounts:)`, plan = today's
  `TransferCalculator` plan at the stored income):

| Case | When |
|---|---|
| `.noEmergencyAccount` | No `.emergency` account |
| `.noTarget` | No multiplier, or income 0 |
| `.funded(target)` | balance ≥ target |
| `.onTrack(months, monthlyContribution, remaining, target)` | months = ⌈(target − balance) ÷ plan's emergency allocation⌉ |
| `.notFunded(remaining, target)` | Short of target but the plan allocates 0 (savings 0, split amount 0, nothing left after expenses) |

Both allocation modes give the fund the same amount every month until the last, which only tops it
up, so the closed form is exact for a constant income. The ETA month is
`completionMonth(startingIn: history.nextUnplannedMonth(after: now))`: contributions start this
month, or next month once this month already has a `MonthlyRecord` (its transfer is already in the
balance). Shown as "Full around March 2027 (in 4 months), adding 1,500 RON a month".

## 2. Upcoming bills

Enabled annual expenses only.

- **monthsUntilDue** = (dueMonth − currentMonth + 12) mod 12 (0 = due this month).
- **nextDueDate** = first day of that month.
- **monthlySetAside** = annual amount ÷ monthsUntilDue, in cents; nil when due this month (the
  whole amount is needed now) or without a due month.
- **Sort**: dated bills by monthsUntilDue then name; bills without a due month after them, by name
  ("No due month set").
- **Funding account**: same rule as `TransferCalculator.distributeExpenses` — a bill linked to an
  existing non-primary account "Builds up in <account>"; unlinked, linked to primary, or linked to a
  deleted account is "Paid from Primary".
- **Primary is the intended home for annual costs.** Each month's share of an annual expense stays
  in Primary and compounds there until the payment comes due (car insurance etc.); Primary pays it
  automatically. "Paid from Primary" is therefore shown neutrally — no warning or nudge to relink.

## 3. What-if sandbox

`WhatIfScenario` (default = no change, `isUnchanged`):

| Control | Field | Effect on the in-memory copy |
|---|---|---|
| Salary slider −50%…+50%, 5% steps | `salaryChange` | income × (1 + change), cents; the emergency target moves with it |
| Extra monthly expense | `extraMonthlyExpense` | an extra unlinked monthly expense (paid from primary) |
| "Try a different savings rate" + slider 0–100% | `savingsRate` | allocation becomes prioritized + percentage at that rate, boost off |
| Per-expense toggles | `excludedExpenseIds` | those expenses are dropped |

`WhatIfBaseline.outcome(for:)` → `WhatIfOutcome`: income, total expenses, **monthly savings**
(`plan.totalSavings`), **remaining money**, shortfall, **saved in 12 months**, emergency outlook.
"Saved in 12 months" simulates 12 New Months with `TransferCalculator`, adding each allocation to
the account copies, so a fund that fills stops taking money (and, with no savings account, the
year stops saving). The rate control starts at `currentSavingsRate`: the effective percentage in
percentage mode, else the plan's savings ÷ available income.

The screen shows before → after (before struck through, after tinted teal when better, red when
worse), a critical banner on a shortfall, and a toolbar **Reset**. Reloads (any save) keep the
scenario but drop excluded ids that no longer exist. Nothing is persisted.

## 4. History

`HistoryTrend(history:)` turns `MonthlyHistory` (newest first) into points oldest first (month,
income, expenses, savings, remaining, transfersExecuted).

- `hasTrend` needs ≥ 2 months; otherwise "History builds up each New Month" (and the single month
  still appears in the list).
- `averageSavings` = Σ savings ÷ months (cents); `savingsRate` = Σ savings ÷ Σ income.
- **Chart** (Swift Charts, last 12 months): stacked bars of *Saved* (teal accent) and *Left over*
  (gray), with *Income* as a line on the same axis — the gap between the bars and the line is what
  expenses took. One y-axis (RON, compact labels), legend at the bottom, `chartXSelection` scrubbing
  shows the month's numbers above the chart. VoiceOver gets an `AXChartDescriptor` (three series
  over the months; audio graph).
- **List**, newest first: month, income · saved, "Transfers done" ✓ / "Transfers pending".

---

## UI notes

- `NavigationStack` + `ScrollView`, large title "Insights"; cards use `InsightCard`
  (`.fill.quaternary` rounded rectangle, not glass). Glass only on controls ("Open sandbox"
  `.buttonStyle(.glass)`, the amount field, toolbar).
- Dynamic Type: text styles throughout; bill rows stack vertically at accessibility sizes,
  history rows and what-if rows use `ViewThatFits`; the chart height is `@ScaledMetric`.
- VoiceOver: card titles are headers; rows combine into one element; what-if rows read
  "<after>, was <before>"; sliders expose their value text.
- Strings: `Text(_:bundle: .module, comment:)` / `String(localized:bundle: .module, comment:)` so
  Xcode extracts them; English + Romanian in `Insights/Resources/Localizable.xcstrings`.
  `LocalizationCatalogTests` checks every key has Romanian and every plain literal is in the catalog.
  Relative months ("in 4 months" / "peste 4 luni") come from `RelativeDateTimeFormatter`, so plurals
  are the system's.

## Not done (yet)

- The on-device Foundation Models "monthly recap" from [Diameris-AI-Features.md](./Diameris-AI-Features.md)
  was left out; if added, gate on `SystemLanguageModel.default.availability`, feed it only numbers
  these Domain types already computed, and keep a deterministic fallback.

## Tests

| Suite | Covers |
|---|---|
| Domain `FinancialStandingTests` | Runway formula, disabled expenses, no expenses, overdrawn savings, outlook from today's plan |
| Domain `EmergencyFundOutlookTests` | Every outlook case, rounding up, split mode, completion month, next unplanned month |
| Domain `UpcomingBillsTests` | Sorting from the current month, set-aside, undated bills, filtering, paid-from-primary rule |
| Domain `WhatIfTests` | Each control, clamping, shortfall, 12-month projection (with and without a savings account), baseline untouched, current rate |
| Domain `HistoryTrendTests` | Ordering, averages, < 2 months |
| Insights `InsightsViewModelTests` | Load, bills, next contribution month, clear |
| Insights `WhatIfModelTests` | Before/after, expense toggles, reset, rate override, reload keeps the scenario |
| Insights `LocalizationCatalogTests` | Romanian for every key; literals present in the catalog |
