//
//  DiamerisApp.swift
//  Diameris
//
//  Created by Vlad Stanescu on 22.12.2025.
//

import SwiftUI
import SwiftData
import os
import Onboarding
import Persistence
import DesignSystem
import Utilities

@main
struct DiamerisApp: App {
    @State private var storeLoader = StoreLoader()
    @State private var autoBackup = AutoBackup()
    @State private var paydayReminders = PaydayReminders()

    var body: some Scene {
        WindowGroup {
            switch storeLoader.state {
            case .ready(let container):
                RootView()
                    .modelContainer(container)
                    .environment(autoBackup)
                    .environment(paydayReminders)
            case .failed(let errorDescription):
                StoreRecoveryView(
                    errorDescription: errorDescription,
                    backupFolderName: autoBackup.folderName,
                    onRetry: storeLoader.retry
                )
            }
        }
    }
}

private struct RootView: View {
    @AppStorage(AppStorageKeys.onboardingCompleted) private var onboardingCompleted = false
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Environment(AutoBackup.self) private var autoBackup
    @Environment(PaydayReminders.self) private var paydayReminders
    @State private var showMainTab = false
    @State private var saveFailed = false

    var body: some View {
        ZStack {
            if showMainTab {
                MainTabView()
                    .transition(.opacity)
            }

            if !onboardingCompleted {
                OnboardingContainerView { result in
                    completeOnboarding(with: result)
                }
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: AnimationDuration.medium), value: onboardingCompleted)
        .animation(.easeInOut(duration: AnimationDuration.medium), value: showMainTab)
        .onAppear {
            if onboardingCompleted {
                showMainTab = true
            }
        }
        .onChange(of: onboardingCompleted) { _, newValue in
            if !newValue {
                showMainTab = false
            }
        }
        .saveFailedAlert(isPresented: $saveFailed)
        .onChange(of: scenePhase) { _, phase in
            guard onboardingCompleted else { return }
            switch phase {
            case .background:
                Task { await autoBackup.backUpIfDue(from: modelContext) }
            case .active:
                // Keeps a year of reminders queued, and picks up a payday changed by an import.
                Task { await paydayReminders.reschedule(from: modelContext) }
            default:
                break
            }
        }
    }

    private func completeOnboarding(with result: OnboardingResult) -> Bool {
        do {
            try modelContext.saveOnboarding(result)
        } catch {
            // Stay in onboarding so the user can retry instead of landing on an empty dashboard.
            Logger.persistence.error("Saving onboarding failed: \(error)")
            HapticManager.error()
            saveFailed = true
            return false
        }

        KeyboardHelper.dismiss()

        // Let the keyboard finish dismissing before the cross-fade.
        Task {
            try? await Task.sleep(for: .milliseconds(100))
            showMainTab = true
            try? await Task.sleep(for: .milliseconds(50))
            onboardingCompleted = true
        }
        return true
    }
}
