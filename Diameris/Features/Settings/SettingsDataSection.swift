import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import os
import DesignSystem
import Persistence
import Utilities

/// Export, import and automatic backups. The form must apply `settingsDataPresentations()`,
/// which hosts this section's file pickers and alerts.
struct SettingsDataSection: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AutoBackup.self) private var autoBackup
    @Environment(SettingsDataState.self) private var state

    var body: some View {
        Section {
            Button(action: prepareExport) {
                Label(String(localized: "Export Backup", comment: "Settings button that saves a backup file"), systemImage: "square.and.arrow.up")
            }
            Button {
                state.pickFile(for: .backupFile)
            } label: {
                Label(String(localized: "Import Backup…", comment: "Settings button that restores a backup file"), systemImage: "square.and.arrow.down")
            }
        } header: {
            Text(String(localized: "Data", comment: "Settings section header for backup and restore"))
        } footer: {
            Text(String(
                localized: "Export saves all your data as a file. Importing a backup replaces all data on this device.",
                comment: "Footer of the Data section in Settings"
            ))
        }

        Section {
            if let folderName = autoBackup.folderName {
                LabeledContent(String(localized: "Folder", comment: "Label for the automatic backup folder"), value: folderName)
                LabeledContent(String(localized: "Last Backup", comment: "Label for when the last automatic backup ran")) {
                    lastBackupText
                }
                if autoBackup.folderUnavailable {
                    Label {
                        Text(String(localized: "The folder can't be reached. Choose it again.", comment: "Warning when the backup folder is missing or inaccessible"))
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(DiamerisColors.warning)
                    }
                }
                backUpNowButton
                chooseFolderButton(title: String(localized: "Change Folder…", comment: "Button that picks a different backup folder"))
                Button(String(localized: "Turn Off Automatic Backup", comment: "Button that stops automatic backups")) {
                    autoBackup.turnOff()
                }
            } else {
                chooseFolderButton(title: String(localized: "Choose Backup Folder…", comment: "Button that turns on automatic backups"))
            }
        } header: {
            Text(String(localized: "Automatic Backup", comment: "Settings section header"))
        } footer: {
            Text(String(
                localized: "Once a day, when you leave the app, Diameris saves a backup to this folder and keeps the last 12. Choose a folder in iCloud Drive to keep a copy off this device.",
                comment: "Footer explaining automatic backups"
            ))
        }
    }

    // MARK: - Rows

    private var backUpNowButton: some View {
        Button {
            Task { await state.backUpNow(autoBackup: autoBackup, context: modelContext) }
        } label: {
            HStack {
                Label(String(localized: "Back Up Now", comment: "Button that writes a backup to the folder immediately"), systemImage: "arrow.clockwise.icloud")
                Spacer()
                if autoBackup.isBackingUp {
                    ProgressView()
                }
            }
        }
        .disabled(autoBackup.isBackingUp)
    }

    private func chooseFolderButton(title: String) -> some View {
        Button {
            state.pickFile(for: .folder)
        } label: {
            Label(title, systemImage: "folder.badge.gearshape")
        }
    }

    @ViewBuilder
    private var lastBackupText: some View {
        if let lastBackupAt = autoBackup.lastBackupAt {
            Text(lastBackupAt, format: .relative(presentation: .named))
        } else {
            Text(String(localized: "Never", comment: "Shown when no automatic backup has run yet"))
        }
    }

    private func prepareExport() {
        do {
            let backup = try modelContext.makeBackup(appVersion: Bundle.main.versionDescription)
            state.export(BackupFile(
                data: try backup.encodedJSON(),
                fileName: BackupSchedule.datedFileName(for: backup.exportedAt)
            ))
        } catch {
            Logger.persistence.error("Preparing a backup for export failed: \(error)")
            state.show(.exportFailed)
        }
    }
}

extension View {
    /// Hosts `SettingsDataSection`'s pickers, confirmation and alerts. Apply it to the Form, not
    /// the section: Form builds rows and sections lazily, so a presentation attached to one
    /// scrolled off screen (likely at large text sizes) never appears.
    func settingsDataPresentations() -> some View {
        modifier(SettingsDataPresentations())
    }
}

// MARK: - Presentations

/// What the Data rows asked to present, shared with the presentations hosted on the Form.
@Observable
private final class SettingsDataState {
    var exportFile: BackupFile?
    var isExporting = false

    var importPurpose = ImportPurpose.backupFile
    var isImporting = false

    var pendingRestore: DiamerisBackup?
    var isConfirmingRestore = false

    var message: DataMessage?
    var isShowingMessage = false

    func export(_ file: BackupFile) {
        exportFile = file
        isExporting = true
    }

    func pickFile(for purpose: ImportPurpose) {
        importPurpose = purpose
        isImporting = true
    }

    func show(_ message: DataMessage) {
        self.message = message
        isShowingMessage = true
    }

    func backUpNow(autoBackup: AutoBackup, context: ModelContext) async {
        do {
            try await autoBackup.backUpNow(from: context)
            HapticManager.success()
        } catch {
            Logger.persistence.error("Backing up failed: \(error)")
            HapticManager.error()
            show(.folderUnavailable)
        }
    }
}

/// A successful import dismisses Settings, because the form's unsaved copy of the old profile
/// would otherwise overwrite the restored one on Save.
private struct SettingsDataPresentations: ViewModifier {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(AutoBackup.self) private var autoBackup
    @Environment(PaydayReminders.self) private var paydayReminders

    @State private var state = SettingsDataState()

    func body(content: Content) -> some View {
        @Bindable var state = state
        content
            .environment(state)
            .fileExporter(
                isPresented: $state.isExporting,
                item: state.exportFile,
                contentTypes: [.json],
                defaultFilename: state.exportFile?.fileName
            ) { result in
                if case .failure(let error) = result {
                    Logger.persistence.error("Exporting a backup failed: \(error)")
                    state.show(.exportFailed)
                }
            }
            .fileImporter(
                isPresented: $state.isImporting,
                allowedContentTypes: state.importPurpose.contentTypes
            ) { result in
                handleImport(result)
            }
            .confirmationDialog(
                String(localized: "Replace All Data?", comment: "Title of the confirmation before importing a backup"),
                isPresented: $state.isConfirmingRestore,
                titleVisibility: .visible,
                presenting: state.pendingRestore
            ) { backup in
                Button(String(localized: "Replace All Data", comment: "Destructive button that imports a backup"), role: .destructive) {
                    restore(backup)
                }
                Button(String(localized: "Cancel"), role: .cancel) {}
            } message: { backup in
                Text(restoreSummary(for: backup))
            }
            .alert(
                state.message?.title ?? "",
                isPresented: $state.isShowingMessage,
                presenting: state.message
            ) { _ in
                Button("OK".localized, role: .cancel) {}
            } message: { message in
                Text(message.body)
            }
    }

    // MARK: - Import

    private func handleImport(_ result: Result<URL, any Error>) {
        guard case .success(let url) = result else { return }
        switch state.importPurpose {
        case .folder:
            useBackupFolder(url)
        case .backupFile:
            readBackup(at: url)
        }
    }

    private func readBackup(at url: URL) {
        let accessing = url.startAccessingSecurityScopedResource()
        defer {
            if accessing { url.stopAccessingSecurityScopedResource() }
        }
        do {
            state.pendingRestore = try DiamerisBackup.decodeJSON(Data(contentsOf: url))
            state.isConfirmingRestore = true
        } catch let error as BackupError {
            state.show(DataMessage(error))
        } catch is DecodingError {
            state.show(.notABackup)
        } catch {
            Logger.persistence.error("Reading a backup file failed: \(error)")
            state.show(.unreadable)
        }
    }

    private func restore(_ backup: DiamerisBackup) {
        guard saveCopyBeforeImport() else {
            HapticManager.error()
            state.show(.safetyCopyFailed)
            return
        }
        do {
            // DataObserver sees this save and reloads every tab.
            try modelContext.restore(from: backup)
            HapticManager.success()
            Task { [paydayReminders, modelContext] in await paydayReminders.reschedule(from: modelContext) }
            dismiss()
        } catch {
            Logger.persistence.error("Restoring a backup failed: \(error)")
            HapticManager.error()
            state.show(.restoreFailed)
        }
    }

    /// The data being replaced, kept beside the launch snapshots in case the import was a mistake.
    /// Returns false when the copy couldn't be saved; the import must not go ahead without it.
    private func saveCopyBeforeImport() -> Bool {
        do {
            let current = try modelContext.makeBackup(appVersion: Bundle.main.versionDescription)
            guard current.profile != nil else { return true }
            let directory = StoreLoader.backupsDirectory
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let name = "Before-Import-\(StoreSnapshots.timestamp(for: current.exportedAt)).json"
            try current.encodedJSON().write(to: directory.appending(path: name), options: .atomic)
            return true
        } catch {
            Logger.persistence.error("Saving a copy before import failed: \(error)")
            return false
        }
    }

    private func restoreSummary(for backup: DiamerisBackup) -> String {
        let date = backup.exportedAt.formatted(date: .long, time: .shortened)
        let accounts = backup.accounts.count
        let expenses = backup.expenses.count
        return String(
            localized: "Backup from \(date) (accounts: \(accounts), expenses: \(expenses)). Everything currently on this device will be replaced. This can't be undone.",
            comment: "Confirmation message before importing; arguments are the backup date and counts"
        )
    }

    // MARK: - Automatic Backup

    private func useBackupFolder(_ url: URL) {
        do {
            try autoBackup.useFolder(at: url)
        } catch {
            Logger.persistence.error("Saving the backup folder failed: \(error)")
            state.show(.folderUnavailable)
            return
        }
        Task { await state.backUpNow(autoBackup: autoBackup, context: modelContext) }
    }
}

// MARK: - Supporting Types

private enum ImportPurpose {
    case backupFile
    case folder

    var contentTypes: [UTType] {
        switch self {
        case .backupFile: [.json]
        case .folder: [.folder]
        }
    }
}

/// The exported JSON, handed to the system's file exporter.
struct BackupFile: Transferable {
    let data: Data
    let fileName: String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { file in
            file.data
        }
    }
}

private struct DataMessage {
    let title: String
    let body: String

    static let exportFailed = DataMessage(
        title: String(localized: "Couldn't Export", comment: "Alert title when exporting a backup fails"),
        body: String(localized: "The backup file couldn't be created. Please try again.", comment: "Alert message when exporting a backup fails")
    )
    static let notABackup = DataMessage(
        title: String(localized: "Not a Diameris Backup", comment: "Alert title when the chosen file isn't a backup"),
        body: String(localized: "This file isn't a Diameris backup, or it's damaged. Nothing was changed.", comment: "Alert message when the chosen file isn't a backup")
    )
    static let unreadable = DataMessage(
        title: String(localized: "Couldn't Read the File", comment: "Alert title when the chosen file can't be read"),
        body: String(localized: "The file couldn't be opened. If it's in iCloud Drive, make sure it has finished downloading. Nothing was changed.", comment: "Alert message when the chosen file can't be read")
    )
    static let restoreFailed = DataMessage(
        title: String(localized: "Couldn't Import", comment: "Alert title when restoring a backup fails"),
        body: String(localized: "The backup couldn't be imported. Your existing data was not changed.", comment: "Alert message when restoring a backup fails")
    )
    static let safetyCopyFailed = DataMessage(
        title: String(localized: "Couldn't Import", comment: "Alert title when restoring a backup fails"),
        body: String(
            localized: "A copy of your current data couldn't be saved first, so the backup wasn't imported. Your existing data was not changed.",
            comment: "Alert message when the safety copy made before an import can't be saved, so the import is cancelled"
        )
    )
    static let folderUnavailable = DataMessage(
        title: String(localized: "Couldn't Back Up", comment: "Alert title when writing to the backup folder fails"),
        body: String(localized: "The backup folder can't be reached. Choose the folder again, or pick a different one.", comment: "Alert message when writing to the backup folder fails")
    )

    init(title: String, body: String) {
        self.title = title
        self.body = body
    }

    init(_ error: BackupError) {
        switch error {
        case .unsupportedFormatVersion:
            self = DataMessage(
                title: String(localized: "Backup Too New", comment: "Alert title when a backup comes from a newer app version"),
                body: String(localized: "This backup was made by a newer version of Diameris. Update the app, then try again. Nothing was changed.", comment: "Alert message when a backup comes from a newer app version")
            )
        case .missingProfile:
            self = DataMessage(
                title: String(localized: "Empty Backup", comment: "Alert title when a backup has no data"),
                body: String(localized: "This backup doesn't contain any data to import. Nothing was changed.", comment: "Alert message when a backup has no data")
            )
        case .duplicateIds:
            self = .notABackup
        }
    }
}
