import Foundation

/// When automatic backups run, what their files are called, and which old copies are pruned.
public enum BackupSchedule {
    /// Overwritten by every backup, so the newest copy is always at a predictable name.
    public static let latestFileName = "Diameris-Backup-latest.json"

    /// Dated copies kept in the backup folder; older ones are deleted after each backup.
    public static let keptDatedCopies = 12

    /// Launch snapshots of the raw store kept in Application Support.
    public static let keptLaunchSnapshots = 5

    private static let fileNamePrefix = "Diameris-Backup-"
    private static let fileNameExtension = ".json"

    /// `Diameris-Backup-2026-11-01.json`, in the user's calendar day. One file per day, so a
    /// second backup the same day replaces the first.
    public static func datedFileName(for date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        let day = String(
            format: "%04d-%02d-%02d",
            parts.year ?? 0, parts.month ?? 0, parts.day ?? 0
        )
        return fileNamePrefix + day + fileNameExtension
    }

    /// At most one automatic backup per calendar day.
    public static func isAutomaticBackupDue(lastBackup: Date?, now: Date, calendar: Calendar = .current) -> Bool {
        guard let lastBackup else { return true }
        return !calendar.isDate(lastBackup, inSameDayAs: now)
    }

    /// The dated copies beyond the newest `keeping`. Other files (including `latestFileName`
    /// and anything the user put in the folder) are never returned.
    public static func datedCopiesToPrune(_ fileNames: [String], keeping: Int = keptDatedCopies) -> [String] {
        let datedCopies = fileNames.filter(isDatedCopy)
        return oldest(datedCopies, beyond: keeping)
    }

    /// Names that sort chronologically (ISO dates or timestamps), newest kept.
    public static func oldest(_ names: [String], beyond keeping: Int) -> [String] {
        Array(names.sorted(by: >).dropFirst(max(keeping, 0)))
    }

    private static func isDatedCopy(_ fileName: String) -> Bool {
        guard fileName.hasPrefix(fileNamePrefix), fileName.hasSuffix(fileNameExtension) else { return false }
        let day = fileName.dropFirst(fileNamePrefix.count).dropLast(fileNameExtension.count)
        return day.wholeMatch(of: /\d{4}-\d{2}-\d{2}/) != nil
    }
}
