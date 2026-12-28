import Foundation
import Testing
@testable import Domain

struct BackupScheduleTests {
    static let bucharest: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Bucharest")!
        return calendar
    }()

    static func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        bucharest.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    @Test func `Dated file names use the local calendar day`() {
        // 01:00 in Bucharest is still the previous day in UTC.
        let earlyMorning = Self.date(2026, 11, 2, 1)
        #expect(BackupSchedule.datedFileName(for: earlyMorning, calendar: Self.bucharest) == "Diameris-Backup-2026-11-02.json")
    }

    @Test func `An automatic backup runs once per calendar day`() {
        let morning = Self.date(2026, 11, 1, 8)
        #expect(BackupSchedule.isAutomaticBackupDue(lastBackup: nil, now: morning, calendar: Self.bucharest))
        #expect(BackupSchedule.isAutomaticBackupDue(
            lastBackup: morning, now: Self.date(2026, 11, 1, 22), calendar: Self.bucharest
        ) == false)
        #expect(BackupSchedule.isAutomaticBackupDue(
            lastBackup: Self.date(2026, 10, 31, 23), now: Self.date(2026, 11, 1, 0), calendar: Self.bucharest
        ))
    }

    @Test func `Only the oldest dated copies are pruned; other files are left alone`() {
        let dated = (1...14).map { String(format: "Diameris-Backup-2026-10-%02d.json", $0) }
        let others = ["Diameris-Backup-latest.json", "notes.txt", "Diameris-Backup-2026-10-01 copy.json"]

        let pruned = BackupSchedule.datedCopiesToPrune((dated + others).shuffled(), keeping: 12)

        #expect(Set(pruned) == ["Diameris-Backup-2026-10-01.json", "Diameris-Backup-2026-10-02.json"])
    }

    @Test(arguments: [0, 3, 5])
    func `Nothing is pruned while there are no more copies than are kept`(count: Int) {
        let names = (0..<count).map { "2026-11-01T10-00-0\($0)" }
        #expect(BackupSchedule.oldest(names, beyond: 5).isEmpty)
    }
}
