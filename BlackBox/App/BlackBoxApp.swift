//
//  BlackBoxApp.swift
//  BlackBox
//
//  Created by Alexander Boakye on 01/04/2026.
//

import SwiftUI

@main
struct BlackBoxApp: App {
    @AppStorage("appearance") private var appearance = AppTheme.defaultAppearance
    @State private var container: DependencyContainer?
    @State private var launchError: Error?

    var body: some Scene {
        WindowGroup {
            if let container {
                MainTabView(container: container)
                    .preferredColorScheme(preferredColorScheme)
            } else if let launchError {
                ContentUnavailableView(
                    "BlackBox couldn't start",
                    systemImage: Icon.warning.systemName,
                    description: Text(launchError.localizedDescription)
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Palette.surface)
                .preferredColorScheme(preferredColorScheme)
            } else {
                ProgressView("Starting BlackBox…")
                    .tint(Palette.accent)
                    .foregroundStyle(Palette.inkMuted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Palette.surface)
                    .preferredColorScheme(preferredColorScheme)
                    .task { await initContainer() }
            }
        }
    }

    @MainActor
    private func initContainer() async {
        do {
            let newContainer = try DependencyContainer()

            // Best-effort crash recovery: never block app launch on recovery failures.
            await CrashRecoveryService(database: newContainer.database).recoverIfNeeded()

            container = newContainer
        } catch {
            launchError = error
        }
    }

    private var preferredColorScheme: ColorScheme? {
        AppTheme.preferredColorScheme(for: appearance)
    }
}
