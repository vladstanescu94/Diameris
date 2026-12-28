import Foundation
import SwiftData
import UIKit
import os
import Persistence

/// Writes a JSON backup to a folder the user picked once, when the app moves to the background
/// (at most once a day) and on demand. The folder is kept as a bookmark in `UserDefaults`, not
/// in SwiftData, so restoring a backup never changes where backups go.
@Observable
final class AutoBackup {
    enum Failure: Error, Equatable {
        case noFolder
        /// Before onboarding there is nothing worth keeping, and an empty file would replace
        /// the latest real backup.
        case nothingToBackUp
    }

    private(set) var folderName: String?
    private(set) var lastBackupAt: Date?
    /// Set when the last attempt couldn't reach the folder; cleared by the next success.
    private(set) var folderUnavailable = false
    private(set) var isBackingUp = false

    @ObservationIgnored private let defaults: UserDefaults

    private enum Keys {
        static let bookmark = "autoBackup.folderBookmark"
        static let folderName = "autoBackup.folderName"
        static let lastBackupAt = "autoBackup.lastBackupAt"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        folderName = defaults.string(forKey: Keys.folderName)
        lastBackupAt = defaults.object(forKey: Keys.lastBackupAt) as? Date
    }

    // MARK: - Folder

    /// Call with the security-scoped URL the folder picker returned.
    func useFolder(at url: URL) throws {
        let folder = BackupFolder(url: url)
        defaults.set(try folder.bookmarkData(), forKey: Keys.bookmark)
        defaults.set(folder.displayName, forKey: Keys.folderName)
        folderName = folder.displayName
        folderUnavailable = false
    }

    /// Forgets the folder; files already written there are left alone.
    func turnOff() {
        for key in [Keys.bookmark, Keys.folderName, Keys.lastBackupAt] {
            defaults.removeObject(forKey: key)
        }
        folderName = nil
        lastBackupAt = nil
        folderUnavailable = false
    }

    // MARK: - Backing Up

    func backUpIfDue(from context: ModelContext) async {
        guard folderName != nil,
              BackupSchedule.isAutomaticBackupDue(lastBackup: lastBackupAt, now: .now) else { return }
        do {
            try await backUp(from: context)
            Logger.persistence.info("Automatic backup written")
        } catch Failure.nothingToBackUp {
            return
        } catch {
            Logger.persistence.error("Automatic backup failed: \(error)")
        }
    }

    func backUpNow(from context: ModelContext) async throws {
        try await backUp(from: context)
    }

    private func backUp(from context: ModelContext) async throws {
        guard let bookmark = defaults.data(forKey: Keys.bookmark) else { throw Failure.noFolder }
        guard !isBackingUp else { return }

        let backup = try context.makeBackup(appVersion: Bundle.main.versionDescription)
        guard backup.profile != nil else { throw Failure.nothingToBackUp }
        let data = try backup.encodedJSON()

        isBackingUp = true
        defer { isBackingUp = false }
        // Leaving the app suspends it within seconds; this keeps it running until the write ends.
        let backgroundTask = BackgroundTask(name: "Diameris backup")
        defer { backgroundTask.end() }

        let written: Written
        do {
            written = try await Self.write(data, toFolderIn: bookmark)
        } catch {
            folderUnavailable = true
            throw error
        }
        if let refreshedBookmark = written.refreshedBookmark {
            defaults.set(refreshedBookmark, forKey: Keys.bookmark)
        }
        // The bookmark follows a renamed or moved folder, so show its current name.
        folderName = written.folderName
        defaults.set(written.folderName, forKey: Keys.folderName)

        let now = Date.now
        folderUnavailable = false
        lastBackupAt = now
        defaults.set(now, forKey: Keys.lastBackupAt)
    }

    private struct Written: Sendable {
        let folderName: String
        /// Set when the stored bookmark went stale and was recreated.
        let refreshedBookmark: Data?
    }

    /// Off the main actor: iCloud Drive's file coordination can block while it syncs.
    @concurrent
    private nonisolated static func write(_ data: Data, toFolderIn bookmark: Data) async throws -> Written {
        let resolved = try BackupFolder.resolve(bookmarkData: bookmark)
        try resolved.folder.write(data)
        return Written(
            folderName: resolved.folder.displayName,
            refreshedBookmark: resolved.isStale ? try? resolved.folder.bookmarkData() : nil
        )
    }
}

/// Ends the background task exactly once: when the work finishes, or when iOS runs out of time
/// (an unended task gets the app killed). After expiry the write is simply suspended with the
/// app; files are written atomically, so it can't leave a half-written backup, and it finishes
/// when the app runs again.
private final class BackgroundTask {
    private var identifier = UIBackgroundTaskIdentifier.invalid

    init(name: String) {
        identifier = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
            Logger.persistence.error("Background time ran out before the backup finished")
            self?.end()
        }
    }

    func end() {
        guard identifier != .invalid else { return }
        UIApplication.shared.endBackgroundTask(identifier)
        identifier = .invalid
    }
}

extension Bundle {
    /// "1.0 (7)", recorded in backups to help when reading an old file.
    var versionDescription: String? {
        guard let version = infoDictionary?["CFBundleShortVersionString"] as? String else { return nil }
        let build = infoDictionary?["CFBundleVersion"] as? String
        return build.map { "\(version) (\($0))" } ?? version
    }
}
