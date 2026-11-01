import Foundation
import Testing
@testable import Persistence

/// A fresh temporary directory, removed when the test's value is released.
final class TemporaryDirectory {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory.appending(path: "BackupFilesTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: url)
    }

    func fileNames(in subpath: String = "") throws -> Set<String> {
        Set(try FileManager.default.contentsOfDirectory(atPath: url.appending(path: subpath).path(percentEncoded: false)))
    }
}

struct BackupFolderTests {
    let directory: TemporaryDirectory
    let calendar = Calendar(identifier: .gregorian)

    init() throws {
        directory = try TemporaryDirectory()
    }

    private func day(_ day: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 10, day: day, hour: 12))!
    }

    @Test func `A backup writes the latest file and a dated copy with the same contents`() throws {
        let folder = BackupFolder(url: directory.url)
        let data = Data("{\"formatVersion\":1}".utf8)

        let datedURL = try folder.write(data, date: day(5), calendar: calendar)

        #expect(datedURL.lastPathComponent == "Diameris-Backup-2026-10-05.json")
        #expect(try directory.fileNames() == ["Diameris-Backup-2026-10-05.json", "Diameris-Backup-latest.json"])
        #expect(try Data(contentsOf: directory.url.appending(path: "Diameris-Backup-latest.json")) == data)
    }

    @Test func `Only the newest twelve dated copies are kept, and the user's own files stay`() throws {
        let folder = BackupFolder(url: directory.url)
        try Data("mine".utf8).write(to: directory.url.appending(path: "notes.txt"))

        for dayOfMonth in 1...14 {
            try folder.write(Data("\(dayOfMonth)".utf8), date: day(dayOfMonth), calendar: calendar)
        }

        let names = try directory.fileNames()
        #expect(names.count == 12 + 2)
        #expect(names.contains("notes.txt"))
        #expect(names.contains("Diameris-Backup-2026-10-02.json") == false)
        #expect(names.contains("Diameris-Backup-2026-10-03.json"))
        let latest = try Data(contentsOf: directory.url.appending(path: "Diameris-Backup-latest.json"))
        #expect(String(decoding: latest, as: UTF8.self) == "14")
    }

    @Test func `An old copy that can't be deleted doesn't fail the backup`() throws {
        let folder = BackupFolder(url: directory.url)
        for dayOfMonth in 2...13 {
            try folder.write(Data("\(dayOfMonth)".utf8), date: day(dayOfMonth), calendar: calendar)
        }
        // A non-empty folder that refuses changes stands in for a copy iCloud won't let go of.
        let stuck = directory.url.appending(path: "Diameris-Backup-2026-10-01.json")
        try FileManager.default.createDirectory(at: stuck, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: stuck.appending(path: "locked"))
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: stuck.path(percentEncoded: false))
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: stuck.path(percentEncoded: false))
        }

        let datedURL = try folder.write(Data("14".utf8), date: day(14), calendar: calendar)

        #expect(try Data(contentsOf: datedURL) == Data("14".utf8))
        let latest = try Data(contentsOf: directory.url.appending(path: "Diameris-Backup-latest.json"))
        #expect(String(decoding: latest, as: UTF8.self) == "14")
        let names = try directory.fileNames()
        #expect(names.contains("Diameris-Backup-2026-10-01.json"), "The copy that couldn't be deleted is left")
        #expect(names.contains("Diameris-Backup-2026-10-02.json") == false, "The other old copy is still pruned")
    }

    @Test func `A second backup on the same day replaces that day's copy`() throws {
        let folder = BackupFolder(url: directory.url)
        try folder.write(Data("morning".utf8), date: day(5), calendar: calendar)
        try folder.write(Data("evening".utf8), date: day(5), calendar: calendar)

        let dated = try Data(contentsOf: directory.url.appending(path: "Diameris-Backup-2026-10-05.json"))
        #expect(String(decoding: dated, as: UTF8.self) == "evening")
    }

    @Test func `A bookmark resolves back to the same folder`() throws {
        let folder = BackupFolder(url: directory.url)
        let resolved = try BackupFolder.resolve(bookmarkData: try folder.bookmarkData())
        #expect(resolved.folder.url.standardizedFileURL.resolvingSymlinksInPath()
            == directory.url.standardizedFileURL.resolvingSymlinksInPath())
    }

    @Test func `Writing to a folder that no longer exists throws`() throws {
        let missing = BackupFolder(url: directory.url.appending(path: "gone"))
        #expect(throws: (any Error).self) {
            try missing.write(Data("x".utf8), date: day(1), calendar: calendar)
        }
    }

    @Test(arguments: [
        (".Diameris-Backup-2026-10-01.json.icloud", "Diameris-Backup-2026-10-01.json"),
        ("Diameris-Backup-2026-10-01.json", "Diameris-Backup-2026-10-01.json"),
        (".hidden", ".hidden")
    ])
    func `iCloud placeholders are matched by the name of the file they stand for`(placeholder: String, expected: String) {
        #expect(BackupFolder.cloudFileName(for: placeholder) == expected)
    }
}

struct StoreSnapshotsTests {
    let directory: TemporaryDirectory
    var storeURL: URL { directory.url.appending(path: "default.store") }
    var backupsURL: URL { directory.url.appending(path: "Backups") }

    init() throws {
        directory = try TemporaryDirectory()
    }

    private func writeStore(_ contents: String, wal: String? = "wal") throws {
        try Data(contents.utf8).write(to: storeURL)
        if let wal {
            try Data(wal.utf8).write(to: URL(filePath: storeURL.path(percentEncoded: false) + "-wal"))
        }
    }

    private func minute(_ minute: Int) -> Date {
        Date(timeIntervalSince1970: 1_793_000_000 + Double(minute) * 60)
    }

    @Test func `Nothing is copied before the first store exists`() throws {
        #expect(try StoreSnapshots.snapshot(storeAt: storeURL, into: backupsURL, now: minute(0)) == nil)
        #expect(StoreSnapshots.snapshots(in: backupsURL).isEmpty)
    }

    @Test func `The store and its WAL file are copied into a timestamped folder`() throws {
        try writeStore("v1")

        let snapshot = try #require(try StoreSnapshots.snapshot(storeAt: storeURL, into: backupsURL, now: minute(0)))

        #expect(try directory.fileNames(in: "Backups/\(snapshot.lastPathComponent)") == ["default.store", "default.store-wal"])
        #expect(snapshot.lastPathComponent.contains(":") == false)
        #expect(try Data(contentsOf: snapshot.appending(path: "default.store")) == Data("v1".utf8))
    }

    @Test func `An unchanged store isn't copied again, so relaunching can't push out good copies`() throws {
        try writeStore("v1")
        try StoreSnapshots.snapshot(storeAt: storeURL, into: backupsURL, now: minute(0))

        #expect(try StoreSnapshots.snapshot(storeAt: storeURL, into: backupsURL, now: minute(1)) == nil)
        #expect(StoreSnapshots.snapshots(in: backupsURL).count == 1)
    }

    @Test func `The -shm index, rewritten on every open, is neither copied nor counted as a change`() throws {
        let shm = URL(filePath: storeURL.path(percentEncoded: false) + "-shm")
        try writeStore("v1")
        try Data("index 1".utf8).write(to: shm)
        let snapshot = try #require(try StoreSnapshots.snapshot(storeAt: storeURL, into: backupsURL, now: minute(0)))
        #expect(try directory.fileNames(in: "Backups/\(snapshot.lastPathComponent)").contains("default.store-shm") == false)

        try Data("index 2".utf8).write(to: shm)

        #expect(try StoreSnapshots.snapshot(storeAt: storeURL, into: backupsURL, now: minute(1)) == nil)
    }

    @Test func `Only the newest five snapshots are kept`() throws {
        for version in 1...7 {
            try writeStore("v\(version)")
            try StoreSnapshots.snapshot(storeAt: storeURL, into: backupsURL, now: minute(version))
        }

        let snapshots = StoreSnapshots.snapshots(in: backupsURL)
        #expect(snapshots.count == 5)
        let newest = try #require(snapshots.first)
        let oldest = try #require(snapshots.last)
        #expect(try Data(contentsOf: newest.appending(path: "default.store")) == Data("v7".utf8))
        #expect(try Data(contentsOf: oldest.appending(path: "default.store")) == Data("v3".utf8))
    }

    @Test func `Snapshotting never modifies the live store`() throws {
        try writeStore("live", wal: "pending")
        try StoreSnapshots.snapshot(storeAt: storeURL, into: backupsURL, now: minute(0))

        #expect(try Data(contentsOf: storeURL) == Data("live".utf8))
        #expect(StoreSnapshots.storeFiles(for: storeURL).map(\.lastPathComponent) == ["default.store", "default.store-wal"])
    }
}
