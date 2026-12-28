import SwiftUI
import os
import DesignSystem

/// Shown instead of the app when the data store can't be opened. Offers to share the raw store
/// files and launch snapshots, and to try again. Never deletes, moves or overwrites anything.
struct StoreRecoveryView: View {
    let errorDescription: String
    let backupFolderName: String?
    let onRetry: () -> Void

    @State private var recoveryFiles: [URL] = []
    @State private var filesUnavailable = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.lg) {
                    header
                    explanation
                    actions
                    technicalDetails
                }
                .padding(Spacing.lg)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.hidden)
            .navigationTitle(String(localized: "Data Recovery", comment: "Title of the screen shown when the app can't open its data"))
            .navigationBarTitleDisplayMode(.inline)
        }
        .task {
            prepareFiles()
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            Image(systemName: "externaldrive.badge.exclamationmark")
                .font(.largeTitle)
                .foregroundStyle(DiamerisColors.accentPrimary)
                .accessibilityHidden(true)

            Text(String(localized: "Diameris Can't Open Your Data", comment: "Heading when the data store fails to open"))
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
        }
    }

    private var explanation: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            Text(String(
                localized: "Your data is still on this device and nothing has been deleted. Try again first. If the problem continues, share the data files below so they can be recovered.",
                comment: "Explanation on the data recovery screen"
            ))

            if let backupFolderName {
                Text(String(
                    localized: "Your automatic backups are in the “\(backupFolderName)” folder in the Files app.",
                    comment: "Recovery screen hint; the argument is the backup folder's name"
                ))
            }
        }
        .foregroundStyle(.secondary)
    }

    private var actions: some View {
        VStack(spacing: Spacing.sm) {
            Button(action: onRetry) {
                Label(String(localized: "Try Again", comment: "Button that retries opening the data store"), systemImage: "arrow.clockwise")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .tint(DiamerisColors.accentPrimaryFill)
            .controlSize(.large)

            if !recoveryFiles.isEmpty {
                ShareLink(items: recoveryFiles) {
                    Label(String(localized: "Share Data Files", comment: "Button that shares the raw data store files"), systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
                .controlSize(.large)
            } else if filesUnavailable {
                Text(String(localized: "The data files couldn't be prepared for sharing.", comment: "Shown when copying the store files for sharing fails"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var technicalDetails: some View {
        DisclosureGroup(String(localized: "Technical Details", comment: "Expandable section with the raw error")) {
            Text(errorDescription)
                .font(.footnote.monospaced())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, Spacing.xs)
        }
    }

    private func prepareFiles() {
        do {
            recoveryFiles = try StoreLoader.prepareRecoveryFiles()
        } catch {
            Logger.persistence.error("Preparing recovery files failed: \(error)")
            filesUnavailable = true
        }
    }
}

#Preview {
    StoreRecoveryView(
        errorDescription: "SwiftDataError(_error: SwiftData.SwiftDataError._Error.loadIssueModelContainer)",
        backupFolderName: "Diameris Backups",
        onRetry: {}
    )
}
