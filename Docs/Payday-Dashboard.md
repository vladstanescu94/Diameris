# Payday Dashboard (the new design)

The app's core job: when the salary arrives, know how much to send to which account. The new
dashboard leads with that. The earlier design is still there while both are being tried out.

**Switch:** Settings › "New Dashboard" (`AppStorageKeys.usesPaydayDesign`), **on by default**
(`usesPaydayDesignDefault`). It flips immediately, and each phone has its own. Both designs read and write the same
stored data, so switching back and forth is safe. `MainTabView` passes it to
`DashboardViewModel.usesPaydayDesign`.

## What differs

| | New | Earlier |
|---|---|---|
| Dashboard | `PaydayDashboard`: salary field, transfers, what stays in primary | Monthly Summary, emergency ring, balances, expense breakdown |
| New Month | One page (`PaydayMonthPage`): salary, Emergency and Savings balances, transfers | Steps: salary, every balance, transfers |
| New Month button above the tab bar | Hidden on iOS 26.1+ (26.0 can't hide it) | Shown |
| Balance field in the account editor | Only Emergency, Savings and Other | Every account |
| Joint / Personal balance after a plan | This month's transfer only | Previous balance + transfer |

Primary, Personal and Joint (`AccountType.holdsSpending`) are used up every month and always get
the full planned amount, so what is left in them doesn't matter and isn't asked.

## Dashboard states

| This month | Shows |
|---|---|
| No plan, no salary typed | Salary field, "Same as last month" |
| No plan, salary typed | The transfers as a **preview**, with a line saying nothing is saved yet, "Plan December", "Update savings balances" (opens New Month with the salary filled in) |
| Planned, transfers pending | A list to tick off, "I've made the transfers", "Redo December" |
| Done | The same list under "Sent", "Redo December" |

- The preview builds a `NewMonthFlowModel`, so planning here and in New Month saves the same record.
  A month has one record: a redo replaces it and starts from the balances before the transfers.
- The typed salary lives in `DashboardViewModel.salaryDraft` until the month is saved.
- Ticks (`TickedTransfers`) are kept in user defaults, because iOS may close the app while the user
  is in their banking app. They belong to one saved plan (`plannedAt`), so a redo starts clean.
- A full emergency fund is one line; otherwise the progress card shows.

## In both designs

- **Expenses paid into a savings account count as savings** (`TransferPlan.bills` / `.saved`,
  `MonthlyPlanRecord.bills` / `.saved`) in the summary, Insights history, What-If and the
  expense-load warning. Transfers and stored fields are unchanged.
- **Redoing a month** shows "… already sent" per account when the transfers were made. Accounts that
  need nothing more start ticked, and Copy copies only what is left to send.
- **"Expenses changed since you planned December"** (`MonthlyPlanRecord.expensesChanged(since:)`).
- Transfers are always listed savings first, personal last (`TransferChecklist`).

## Tests

Domain `SavingsExpenseTests`; Dashboard `PaydayDesignTests` (same transfers as the earlier design,
balances after a plan, redo, ticks, order); Expenses `ExpensesViewModelTests` (warning, search).
