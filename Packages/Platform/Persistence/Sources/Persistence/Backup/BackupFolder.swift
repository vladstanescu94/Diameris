import Foundation
import os
import Domain

/// A user-picked folder (typically in iCloud Drive) that receives automatic backups.
///
/// The folder is remembered as a bookmark. Every access is wrapped in
/// `startAccessingSecurityScopedResource()` and goes through `NSFileCoordinator`, because the
/// File Provider (iCloud Drive) may be syncing the same files.
public struct BackupFolder: Sendable {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    public var displayName: String {
        FileManager.default.displayName(atPath: url.path(percentEncoded: false))
    }

    // MARK: - Bookmarks

    /// Call with the URL the folder picker returned.
    public func bookmarkData() throws -> Data {
        try withAccess {
            try url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
        }
    }

    public struct Resolved: Sendable {
        public let folder: BackupFolder
        /// When true, store `folder.bookmarkData()` in place of the old bookmark.
        public let isStale: Bool
    }

    /// Throws when the folder is gone or no longer reachable (e.g. deleted, or iCloud signed out).
    public static func resolve(bookmarkData: Data) throws -> Resolved {
        var isStale = false
        let url = try URL(resolvingBookmarkData: bookmarkData, bookmarkDataIsStale: &isStale)
        return Resolved(folder: BackupFolder(url: url), isStale: isStale)
    }

    // MARK: - Writing

    /// Writes `BackupSchedule.latestFileName` and today's dated copy, then deletes dated copies
    /// beyond `BackupSchedule.keptDatedCopies`. Returns the dated copy's URL. Pruning is
    /// best-effort: an old copy that can't be deleted is logged, and the backup still succeeds.
    @discardableResult
    public func write(_ data: Data, date: Date = .now, calendar: Calendar = .current) throws -> URL {
        try withAccess {
            let datedURL = url.appending(path: BackupSchedule.datedFileName(for: date, calendar: calendar))
            try coordinatedWrite(data, to: datedURL)
            try coordinatedWrite(data, to: url.appending(path: BackupSchedule.latestFileName))
            pruneDatedCopies()
            return datedURL
        }
    }

    private func pruneDatedCopies() {
        let contents: [URL]
        do {
            contents = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)
        } catch {
            Self.logger.error("Listing the backup folder to prune old copies failed: \(error)")
            return
        }
        // iCloud keeps files it hasn't downloaded as ".<name>.icloud" placeholders.
        let byName = Dictionary(
            contents.map { (Self.cloudFileName(for: $0.lastPathComponent), $0) },
            uniquingKeysWith: { local, _ in local }
        )
        for name in BackupSchedule.datedCopiesToPrune(Array(byName.keys)) {
            guard let fileURL = byName[name] else { continue }
            do {
                try coordinatedDelete(fileURL)
            } catch {
                Self.logger.error("Deleting the old backup \(name, privacy: .public) failed: \(error)")
            }
        }
    }

    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Diameris", category: "Backup")

    static func cloudFileName(for fileName: String) -> String {
        guard fileName.hasPrefix("."), fileName.hasSuffix(".icloud") else { return fileName }
        return String(fileName.dropFirst().dropLast(".icloud".count))
    }

    // MARK: - Access

    private func withAccess<T>(_ body: () throws -> T) throws -> T {
        // Returns false for URLs that need no scope (e.g. inside the app's container); proceed anyway.
        let accessing = url.startAccessingSecurityScopedResource()
        defer {
            if accessing { url.stopAccessingSecurityScopedResource() }
        }
        return try body()
    }

    private func coordinatedWrite(_ data: Data, to fileURL: URL) throws {
        try coordinate(fileURL, options: .forReplacing) { target in
            try data.write(to: target, options: .atomic)
        }
    }

    private func coordinatedDelete(_ fileURL: URL) throws {
        try coordinate(fileURL, options: .forDeleting) { target in
            try FileManager.default.removeItem(at: target)
        }
    }

    private func coordinate(
        _ fileURL: URL,
        options: NSFileCoordinator.WritingOptions,
        _ body: (URL) throws -> Void
    ) throws {
        var coordinationError: NSError?
        var bodyError: (any Error)?
        NSFileCoordinator().coordinate(writingItemAt: fileURL, options: options, error: &coordinationError) { target in
            do {
                try body(target)
            } catch {
                bodyError = error
            }
        }
        if let error = coordinationError ?? bodyError {
            throw error
        }
    }
}
