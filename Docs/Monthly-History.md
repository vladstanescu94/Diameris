# Monthly History

Every New Month run is saved as the month's plan: what came in, where it went, and each account's
balance before and after the transfers. One record per calendar month. The Dashboard uses this
month's record for its summary; an Insights/history screen can read all of them.

---

## Read API

Features never import SwiftData. They read plain Domain values:

| Type | Module | What it is |
|---|---|---|
| `MonthlyPlanRecord` | Domain | One month's plan (fields below). |
| `MonthlyAccountSnapshot` | Domain | One account in that plan. |
| `MonthlyHistory` | Domain | All records, **newest month first**, with lookups. |

```swift
let history = MonthlyHistory(records)          // sorts newest first
history.records                                // [MonthlyPlanRecord]
history.record(for: .now)                      // this calendar month's plan, if any
history.latest(before: .now)                   // the newest plan of an earlier month
history.plan(for: .now, livePlan: plan)        // this month's record, else the live plan (MonthPlanFigures)
MonthlyHistory.monthStart(of: date)            // the `month` a record is stored under
```

`record(for:)`, `latest(before:)` and `monthStart(of:)` take an optional `calendar:` (default
`.current`); tests pass a fixed Europe/Bucharest calendar.

Compare and show a record's month with `record.midMonth`. `month` is midnight on the 1st in Romania,
which is still the previous month in London.

**Getting it from storage** (app target or Persistence only):

```swift
// Live, in a view of the app target:
@Query(sort: \MonthlyRecord.month, order: .reverse) private var monthlyRecords: [MonthlyRecord]
let history = MonthlyHistory(monthlyRecords.map { $0.toEntry() })

// One-off:
let history = try modelContext.monthlyHistory()
```

`MainTabView` already queries the records and hands `MonthlyHistory` to the Dashboard through
`StoredDashboardData` (`DashboardDataProvider.monthlyHistory`, default empty). A new feature should
take a `MonthlyHistory` (or `[MonthlyPlanRecord]`) the same way, mapped in the app target.

---

## Record fields

`MonthlyPlanRecord` (Domain) ↔ `MonthlyRecord` (Persistence `@Model`):

| Domain | Stored as | Meaning |
|---|---|---|
| `id` | `id` (unique) | Stable across re-runs of the month. |
| `month` | `month` | First instant of the calendar month the plan is for (`MonthlyHistory.monthStart`). |
| `income` | `incomeAmount` | Salary entered in step 1. |
| `totalExpenses` | `totalExpenses` | The month's expenses (monthly equivalents), the full bill even in a short month. |
| `totalSavings` | `totalSavings` | Allocated to emergency + savings accounts. Excludes remaining money. |
| `remainingMoney` | `remainingMoney` | Left after expenses and savings. |
| `remainingDestination` | `remainingDestinationRaw` (optional) | Where the remaining money went. `nil` only for records written before this field existed. |
| `transfersExecuted` | `transfersExecuted` | The user confirmed every transfer (all ticked, or "I made them all"). `false` = saved with transfers pending. |
| `plannedAt` | `updatedAt ?? createdAt` | When the plan was last saved. `createdAt` is the first run; `updatedAt` the latest re-run. |
| `accounts` | `accountSnapshotsData` (JSON `[AccountSnapshot]`) | One snapshot per account that existed at the time. |
| `shortfall` | — (computed) | `max(0, totalExpenses - income)`. |
| `balancesBefore` / `balancesAfter` | — (computed) | Snapshot balances by account id. |

`MonthlyAccountSnapshot`:

| Field | Meaning |
|---|---|
| `accountId` | Links to `Account.id`. The account may since have been renamed or deleted. |
| `accountName`, `accountType` | As they were at the time (an unknown stored type reads as `.other`). |
| `balanceBefore` | The balance the plan started from: what the user confirmed in step 2. For primary, its balance on record before the month. |
| `transferAmount` | Money moved **into** the account by the plan (savings + linked expenses + remaining money). For primary, minus everything moved out (it is the source). |
| `balanceAfter` | The balance New Month stored on the account. For non-primary accounts `balanceBefore + transferAmount == balanceAfter`; primary is **set** to what it keeps for bills (plus remaining money kept there), as `BalanceReconciler` does. |

Invariant: `income == primary.balanceAfter + Σ non-primary transferAmount` (every unit of income is
either moved or kept in primary).

---

## Writing (upsert rule)

`ModelContext.applyNewMonth(_ record: MonthlyPlanRecord, savingsBoostEnabled:calendar:)` saves
New Month in **one** save:

1. the stored income ← `record.income`;
2. every account with a snapshot ← its `balanceAfter` (accounts without a snapshot keep their balance);
3. the boost choice, when the flow offered one;
4. the month's `MonthlyRecord`:
   - no record whose `month` falls in the same calendar month → insert one;
   - otherwise → **update it in place**: same `id` and `createdAt`, `updatedAt` = `plannedAt`, every
     other field replaced. Any extra records for that month (not expected) are deleted.

Records with `income <= 0` are rejected (`NewMonthError.missingIncome`). On any error — a rejected
record, a failed fetch or a failed save — every change made by the call is rolled back, so autosave
can't persist half a month later. The caller (`MainTabView`) logs it and the sheet stays open with
the user's entries and a "Couldn't Save" alert.

The record itself is built in Domain by `MonthlyPlanRecord.planned(month:plan:accounts:reconciledBalances:transfersExecuted:plannedAt:)`:
balances after come from `BalanceReconciler`, amounts moved from `TransferChecklist`, so the record
holds exactly what the user saw.

**Schema rules.** `MonthlyRecord`'s class name and stored properties are part of the on-disk schema.
`updatedAt` and `remainingDestinationRaw` were added as optionals (lightweight migration). Snapshot
JSON keys are never renamed; new snapshot fields must be optional. A snapshot blob that fails to
decode reads as `[]` and is logged (`Logger.monthlyRecords`, category `MonthlyRecords`) instead of
being silently dropped.

Deleting data: `deleteAllData()` deletes all records. Re-running onboarding (`saveOnboarding`, e.g. after
the DEBUG "Reset Onboarding Flag") keeps earlier months. It replaces the profile, income, expenses,
accounts, allocation and categories, and saves this month's plan as a record with transfers pending,
so New Month doesn't add the same transfers again.

---

## Re-running New Month in the same month

`NewMonthStart` (Domain) decides where a run starts:

| | First run of the month | Re-run (this month has a record) |
|---|---|---|
| Notice in step 1 | — | "You already planned November on November 1. Running it again replaces that plan." |
| Salary quick action | "Same as last month": latest earlier record's income, else the income on record | "Same as this month's plan": the record's income |
| Step 2 seeds | Balances on record | The record's `balanceBefore` (accounts added since: balance on record) |
| Saving | Inserts the month's record | Replaces it in place |

Why: after a run, the stored balances already include its transfers. Planning again from them
would add the same transfers twice (an emergency fund would receive its allocation twice). Starting
from `balanceBefore` makes a re-run with the same inputs produce the same balances
(`NewMonthFlowModelTests › Running New Month twice in a month doesn't count its transfers twice`).

---

## Dashboard: recorded vs live plan

The rule lives in Domain: `MonthlyHistory.plan(for:livePlan:calendar:)` returns `MonthPlanFigures`
(income, expenses, savings, remaining money and destination, shortfall, and the `record` they came
from, nil for the live plan). A record saved before destinations were stored takes the live plan's
destination. `DashboardViewModel.monthSummary(livePlan:now:calendar:)` delegates to it and returns a
`MonthSummary`. Expenses paid into a savings account count as savings there (`bills` / `saved`); the
stored `totalExpenses` and `totalSavings` don't change. See [Payday-Dashboard.md](./Payday-Dashboard.md).

- **This month has a record** → income, expenses, savings, remaining money and destination come
  from the record; status `.planned(month:plannedAt:transfersExecuted:)`, shown as
  "November planned · Nov 1" with a check, or "November planned · transfers pending" with
  an "I've made the transfers" button (`markTransfersDone`), which leaves the balances alone.
- **No record this month** → today's live `TransferCalculator` plan; status `.notPlanned`, shown as
  "Not planned yet this month".

The recorded plan wins because the live plan is computed from post-transfer balances: once the
emergency fund reaches its target the live plan shows 0 to emergency, which is not what was
transferred. The other Dashboard cards (emergency progress, account balances, expense breakdown)
always show current data.

---

## Tests

| Suite | Covers |
|---|---|
| Domain `MonthlyPlanRecordTests` | Building a record (before/moved/after, sums to income), history lookups (incl. last month), month start, recorded vs live plan figures |
| Domain `NewMonthStartTests` | First run vs re-run seeds, income suggestion, accounts added after a plan |
| Domain `TransferChecklistTests` | Merged rows, hidden zero rows, full fund note, primary name and amount |
| Persistence `ModelContextNewMonthTests` | Record written with income/balances, same-month upsert, separate months, full rollback on failure, boost choice |
| Dashboard `NewMonthFlowModelTests` | Flow → record, re-run idempotence, checklist ticks (a tick counts only at the amount it was ticked at, e.g. boost toggled after ticking), pending transfers |
| Dashboard `MonthSummaryTests` | Recorded vs live summary and status |
