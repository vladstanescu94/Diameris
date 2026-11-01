import Foundation
import Domain

/// Raw copies of the SwiftData store taken at launch, before the container opens it, so a store
/// broken by a failed migration or a bad write can still be recovered by hand.
public enum StoreSnapshots {
    /// SQLite keeps recent writes in the `-wal` file; a copy without it would lose them. The
    /// `-shm` index is left out: SQLite rebuilds it, and it changes on every open, so including
    /// it would make every launch look like a new store.
    static let companionSuffixes = ["", "-wal"]

    /// The store file and whichever of its companion files exist.
    public static func storeFiles(for storeURL: URL) -> [URL] {
        companionSuffixes
            .map { URL(filePath: storeURL.path(percentEncoded: false) + $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) }
    }

    /// Copies the store into `directory/<timestamp>/` and deletes snapshots beyond `keeping`.
    /// Returns nil, copying nothing, when no store exists yet or the newest snapshot already
    /// holds identical files, so relaunching a broken store can't push good snapshots out.
    @discardableResult
    public static func snapshot(
        storeAt storeURL: URL,
        into directory: URL,
        now: Date = .now,
        keeping: Int = BackupSchedule.keptLaunchSnapshots
    ) throws -> URL? {
        let files = storeFiles(for: storeURL)
        guard files.contains(where: { $0.lastPathComponent == storeURL.lastPathComponent }) else { return nil }

        let fileManager = FileManager.default
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)

        if let newest = snapshots(in: directory).first, try matches(files, snapshot: newest) {
            return nil
        }

        let destination = directory.appending(path: timestamp(for: now), directoryHint: .isDirectory)
        try fileManager.createDirectory(at: destination, withIntermediateDirectories: true)
        for file in files {
            try fileManager.copyItem(at: file, to: destination.appending(path: file.lastPathComponent))
        }

        let names = snapshots(in: directory).map(\.lastPathComponent)
        for name in BackupSchedule.oldest(names, beyond: keeping) {
            try fileManager.removeItem(at: directory.appending(path: name, directoryHint: .isDirectory))
        }
        return destination
    }

    /// Snapshot folders, newest first.
    public static func snapshots(in directory: URL) -> [URL] {
        let contents = (try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: .skipsHiddenFiles
        )) ?? []
        return contents
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    /// Sortable and valid as a file name on every file system (no colons).
    public static func timestamp(for date: Date) -> String {
        date.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: true))
            .replacing(":", with: "-")
    }

    private static func matches(_ files: [URL], snapshot: URL) throws -> Bool {
        let snapshotFiles = (try? FileManager.default.contentsOfDirectory(atPath: snapshot.path(percentEncoded: false))) ?? []
        guard Set(snapshotFiles) == Set(files.map(\.lastPathComponent)) else { return false }
        for file in files {
            let copy = snapshot.appending(path: file.lastPathComponent)
            guard try Data(contentsOf: file) == Data(contentsOf: copy) else { return false }
        }
        return true
    }
}
