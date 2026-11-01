# Backup and Recovery

The user's only copy of their data is the SwiftData store on their phone. The app is installed
with a free developer account (it expires every 7 days and is reinstalled from Xcode), and there is
no iCloud/CloudKit entitlement. Three layers protect the data:

| Layer | When | Where | Format |
|---|---|---|---|
| Export / Import | On demand, Settings › Data | Wherever the user saves it | JSON (`DiamerisBackup`) |
| Automatic backup | Leaving the app, at most once a day, and "Back Up Now" | A folder the user picked (ideally iCloud Drive) | JSON, `latest` + 12 dated copies |
| Launch snapshot | Every launch where the store changed, before it is opened | `Application Support/Backups/<timestamp>/` | Raw SQLite files, last 5 |

A launch snapshot lives inside the app container: it survives reinstalls from Xcode, but not deleting
the app. Only the JSON backups in an outside folder survive that.

---

## What's Backed Up

Everything in `PersistenceSchema.models`:

| Section | Contents |
|---|---|
| `profile` | name, currency, remaining-money destination, `createdAt`, `paydayWorkingDay`, `paydayReminderEnabled` |
| `incomes` | id, name, amount, frequency, `isActive`, `createdAt` |
| `accounts` | id, name, purpose, type, `isPrimary`, `isPrimarySavings`, emergency multiplier and cap, balance, `sortOrder`, `createdAt` |
| `expenses` | id, name, amount, frequency, icon, `isEnabled`, `linkedAccountId`, `categoryId`, notes, `sortOrder`, `createdAt`, `dueMonth` |
| `customCategories` | id, name, icon, colour, `sortOrder`, `createdAt` |
| `savingsAllocation` | every field of `SavingsAllocation` |
| `monthlyRecords` | every field, including `updatedAt`, `remainingDestination` (stored as `remainingDestinationRaw`) and the account snapshots |

Ids are kept, so an expense's links to its account and category survive a restore. Not backed up:
`UserDefaults` (the onboarding flag, which is restored from the profile at launch, and the
automatic-backup folder).

## File Format

`Domain/Entities/DiamerisBackup.swift`. Pretty-printed JSON with sorted keys and ISO 8601 dates
(`2026-11-01T10:00:00Z`; fractional seconds are accepted on import). Enum-backed fields (frequency,
account type, allocation modes…) are stored as their raw strings.

```json
{
  "formatVersion" : 1,
  "exportedAt" : "2026-11-01T12:18:00Z",
  "appVersion" : "1.0 (1)",
  "profile" : { "name" : "Ana", "currencyCode" : "RON", "remainingMoneyDestination" : "primarySavings" },
  "incomes" : [ … ], "accounts" : [ … ], "expenses" : [ … ],
  "customCategories" : [ … ], "savingsAllocation" : { … }, "monthlyRecords" : [ … ]
}
```

### Versioning rule

- **Adding a field never bumps `formatVersion`.** Make it optional (or decode it with a default
  via `decodeIfPresent`) so older files still import. Unknown keys are ignored, so a file written by
  a newer build still imports into an older one.
- **Bump `formatVersion` only when an older build would read a file wrongly**: a field renamed or
  given a new meaning. Older builds then refuse the file ("Backup Too New") instead of importing it
  incorrectly.
- **A new stored property must be added in three places**: the `@Model`, the matching
  `DiamerisBackup` record, and both directions in `Persistence/ModelContext+Backup.swift`
  (`makeBackup` and `restore`). Anything missing from the backup is lost on restore.
  `ModelContextBackupTests › Every stored property of every model is covered by the backup` fails
  until the new property is also listed in its `backedUpProperties` table (it compares that table
  with the SwiftData schema), and `seedEverything` must give it a non-default value so the round-trip
  test proves it survives.

Fields added after the first format, all decoded with `decodeIfPresent` (older files import with
`nil`/`false`), no version bump:

| Record field | Model property | Added |
|---|---|---|
| `Expense.dueMonth` | `Expense.dueMonth` | annual-expense due month |
| `MonthlyRecord.updatedAt` | `MonthlyRecord.updatedAt` | New Month re-runs |
| `MonthlyRecord.remainingDestination` | `MonthlyRecord.remainingDestinationRaw` | copied as the raw string, so a value from a newer build isn't dropped |
| `Profile.paydayWorkingDay`, `Profile.paydayReminderEnabled` | `UserProfile.paydayWorkingDay`, `.paydayReminderEnabled` | [Payday-and-Safe-to-Spend.md](./Payday-and-Safe-to-Spend.md) |

After an import, Settings reschedules the payday reminders from the restored profile.

### Validation

`DiamerisBackup.decodeJSON(_:)` decodes and then calls `validate()`, which refuses:

| Error | Why |
|---|---|
| `unsupportedFormatVersion` | Written by a build with an incompatible format |
| `missingProfile` | Restoring it would leave the app with no data, back at onboarding |
| `duplicateIds` | Ids are unique in the store, so a duplicate would silently overwrite another row |

A file that isn't JSON, or isn't a backup, fails with a `DecodingError` ("Not a Diameris Backup").

## Restore

`ModelContext.restore(from:)` validates first, then deletes every model and inserts the backup's
rows, in **one** save. If anything fails (a fetch while deleting, an insert, the save), the
context rolls back and the store is left as it was. Every write in `ModelContext+Writes.swift` runs
through `allOrNothing { … }` for this: rolling back only when the save fails left the deletions
queued before an earlier error pending, and the next unrelated save then wrote them.

`deleteAllModels()` deletes one object at a time. `ModelContext.delete(model:)` (a batch delete)
looked equivalent, but `rollback()` doesn't undo it, so a failed save after it left an empty store.
`ModelContextBackupTests › A restore that fails before saving leaves the existing data untouched`
fails with the batch delete put back. The fix also protects `saveOnboarding` and `deleteAllData`.
`… › A restore that fails while deleting leaves nothing for a later save to write` covers the
failure before the inserts.

Before importing, Settings writes the current data to
`Application Support/Backups/Before-Import-<timestamp>.json`, so an import done by mistake can
be undone by importing that file (via Share Data Files on the recovery screen, or by downloading
the app container from Xcode). If that copy can't be saved, the import is cancelled ("A copy of
your current data couldn't be saved first…") and nothing changes. After a successful import,
Settings closes so the form's unsaved copy
of the old profile can't overwrite the restored one. The save triggers `ModelContext.didSave`, which
`DataObserver` turns into a full reload of every tab.

The Data rows only set state; the pickers, confirmation and alerts are hosted on the Settings
`Form` (`settingsDataPresentations()`). Form builds rows and sections lazily, so a presentation
attached to the Data section never appeared when it was scrolled off screen (seen at the largest
text size: "Choose Backup Folder…" did nothing).

## Automatic Backup

`Diameris/Features/Backup/AutoBackup.swift`, with the file work in
`Persistence/Backup/BackupFolder.swift` and the schedule in `Domain/UseCases/BackupSchedule.swift`.

- The user picks a folder once (Settings › Data › Choose Backup Folder…). The folder is kept as a
  `.minimalBookmark` in `UserDefaults` (`autoBackup.folderBookmark`), as Apple's
  ["Providing access to directories"](https://developer.apple.com/documentation/uikit/providing-access-to-directories)
  describes. A stale bookmark is recreated after the next successful write. A renamed or moved folder
  is followed, and its new name is shown.
- Every write calls `startAccessingSecurityScopedResource()` and goes through `NSFileCoordinator`,
  off the main actor (`@concurrent`), inside a `beginBackgroundTask` so leaving the app doesn't
  suspend it mid-write. Its expiration handler ends the task (the task is ended exactly once), so a
  stalled iCloud write can't get the app killed; the write is then suspended with the app and
  finishes when the app runs again. Files are written atomically, so it never leaves
  half a backup.
- Each backup writes `Diameris-Backup-latest.json` and `Diameris-Backup-YYYY-MM-DD.json` (the
  local calendar day, so a second backup on the same day replaces that day's copy). It then deletes
  dated copies beyond the newest 12, including iCloud `.name.icloud` placeholders. Other files in
  the folder are never touched. Pruning is best-effort: a copy that can't be deleted is logged and
  the backup still counts as written.
- Runs when the scene moves to `.background`, at most once per calendar day, and on "Back Up Now".
  It doesn't run before onboarding: an empty backup would replace the latest real one.
- If the folder can't be reached (deleted, iCloud signed out), the write fails, the app keeps
  working, and Settings shows "The folder can't be reached. Choose it again." until a write
  succeeds.

## Launch Snapshot and Recovery Screen

`Diameris/AppDelegate/StoreLoader.swift` opens the store, replacing the old `fatalError`:

1. Before creating the `ModelContainer`, `StoreSnapshots.snapshot(storeAt:into:)` copies
   `default.store` and `default.store-wal` (the URL comes from the same `ModelConfiguration` the
   container uses) into `Application Support/Backups/<timestamp>/`. It keeps the newest 5.
   Nothing is copied if no store exists yet, or if the newest snapshot already holds identical files,
   so relaunching a broken store can't push the good snapshots out. `-shm` is left out: SQLite
   rebuilds it, and it changes on every open.
2. If the container fails to open, `StoreRecoveryView` explains that nothing was deleted. It offers
   **Try Again** and **Share Data Files**: the live store plus every snapshot and saved JSON, copied
   to a temporary folder under distinct names. It names the automatic backup folder if one is set,
   and shows the raw error under Technical Details. Nothing is ever deleted, moved or overwritten.

## Restoring by Hand

| Situation | What to do |
|---|---|
| App works, data wrong | Settings › Data › Import Backup… and pick `Diameris-Backup-latest.json` (or a dated copy, or `Before-Import-….json`). |
| App shows the recovery screen | Try Again. If it keeps failing, Share Data Files to a Mac, then install a build that fixes the problem (e.g. a migration). As a last resort, delete the app, reinstall, finish onboarding with any values, and import the latest JSON backup. |
| Need a raw snapshot | Xcode › Devices and Simulators › the app › Download Container. Snapshots are in `AppData/Library/Application Support/Backups/`. To roll back, replace the container's `default.store` and `-wal` with a snapshot's files (delete the live `-shm`) and Replace Container. |

## Tests

| Suite | Covers |
|---|---|
| `DomainTests/DiamerisBackupTests` | JSON round trip (cents and every later field included), pretty/ISO output, older/minimal files (no payday, due month, update date or destination), newer files with unknown fields, unknown enum values, validation errors, non-backup files |
| `DomainTests/BackupScheduleTests` | Local-day file names, once-a-day rule, pruning only dated copies |
| `PersistenceTests/ModelContextBackupTests` | Every stored property of every model is listed as backed up (schema guard); export → wipe → restore is identical with every property set to a non-default value; later fields survive the JSON path; restore over the same ids; links survive; `didSave` fires; failed restore (while deleting or before saving) and invalid backup leave the store untouched and nothing pending |
| `PersistenceTests/BackupFilesTests` | Folder writes, 12-copy pruning, an undeletable old copy doesn't fail the backup, same-day replace, bookmark round trip, missing folder, iCloud placeholders; snapshots (no store, WAL copied, unchanged store skipped, `-shm` ignored, keep 5, live store untouched) |
