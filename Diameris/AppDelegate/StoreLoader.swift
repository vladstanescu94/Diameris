import Foundation
import SwiftData
import os
import Onboarding
import Persistence

/// Opens the SwiftData store. A store that fails to open shows the recovery screen instead of
/// crashing, and nothing here ever deletes or moves the store.
@Observable
final class StoreLoader {
    enum State {
        case ready(ModelContainer)
        case failed(errorDescription: String)
    }

    private(set) var state: State

    /// Launch snapshots and the copy kept before an import. Inside the app container, so it
    /// survives reinstalls from Xcode but not deleting the app.
    static let backupsDirectory = URL.applicationSupportDirectory.appending(path: "Backups", directoryHint: .isDirectory)

    private static let configuration = ModelConfiguration(
        schema: Schema(PersistenceSchema.models),
        isStoredInMemoryOnly: false
    )

    static var storeURL: URL { configuration.url }

    init() {
        state = Self.open()
    }

    func retry() {
        state = Self.open()
    }

    private static func open() -> State {
        takeLaunchSnapshot()

        let container: ModelContainer
        do {
            container = try ModelContainer(for: Schema(PersistenceSchema.models), configurations: [configuration])
        } catch {
            Logger.persistence.fault("Opening the store failed: \(error)")
            return .failed(errorDescription: String(describing: error))
        }
        repairStoredData(in: container.mainContext)
        restoreOnboardingFlag(in: container.mainContext)
        return .ready(container)
    }

    /// Runs before the container touches the files, so it captures the store as the previous
    /// launch left it, even if this launch's migration then fails.
    private static func takeLaunchSnapshot() {
        do {
            if let snapshot = try StoreSnapshots.snapshot(storeAt: storeURL, into: backupsDirectory) {
                Logger.persistence.info("Saved a launch snapshot at \(snapshot.lastPathComponent, privacy: .public)")
            }
        } catch {
            Logger.persistence.error("Saving a launch snapshot failed: \(error)")
        }
    }

    /// Runs at launch only, so the dev "Reset Onboarding Flag" still reaches onboarding in the
    /// same session.
    private static func restoreOnboardingFlag(in context: ModelContext) {
        do {
            if try context.restoreOnboardingFlag(in: .standard, forKey: AppStorageKeys.onboardingCompleted) {
                Logger.persistence.notice("Restored the onboarding flag from the stored profile")
            }
        } catch {
            Logger.persistence.error("Checking for a stored profile failed: \(error)")
        }
    }

    /// Runs before any view loads data. Idempotent, so it runs on every launch.
    private static func repairStoredData(in context: ModelContext) {
        do {
            switch try context.repairDanglingExpenseLinks() {
            case .nothingToRepair:
                break
            case .relinked(let expenseCount):
                Logger.persistence.notice("Relinked \(expenseCount) expenses to the Joint account")
            case .ambiguous(let expenseCount, let danglingIdCount):
                Logger.persistence.warning(
                    "\(expenseCount) expenses link to \(danglingIdCount) missing accounts; left unchanged"
                )
            }
        } catch {
            Logger.persistence.error("Repairing expense links failed: \(error)")
        }
    }

    // MARK: - Recovery Files

    /// Copies the live store and every launch snapshot into a temporary folder under distinct
    /// names, ready to share. The originals are only read.
    static func prepareRecoveryFiles() throws -> [URL] {
        let fileManager = FileManager.default
        let shareDirectory = fileManager.temporaryDirectory.appending(path: "Diameris-Recovery", directoryHint: .isDirectory)
        try? fileManager.removeItem(at: shareDirectory)
        try fileManager.createDirectory(at: shareDirectory, withIntermediateDirectories: true)

        var sources = StoreSnapshots.storeFiles(for: storeURL).map { ("current", $0) }
        for snapshot in StoreSnapshots.snapshots(in: backupsDirectory) {
            let files = (try? fileManager.contentsOfDirectory(at: snapshot, includingPropertiesForKeys: nil)) ?? []
            sources += files.map { (snapshot.lastPathComponent, $0) }
        }
        let savedBackups = (try? fileManager.contentsOfDirectory(at: backupsDirectory, includingPropertiesForKeys: nil)) ?? []
        sources += savedBackups.filter { $0.pathExtension == "json" }.map { ("saved", $0) }

        return try sources.map { prefix, source in
            let copy = shareDirectory.appending(path: "\(prefix)-\(source.lastPathComponent)")
            try fileManager.copyItem(at: source, to: copy)
            return copy
        }
    }
}
