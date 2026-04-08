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
                    "Unable to Start",
                    systemImage: "exclamationmark.triangle",
                    description: Text(launchError.localizedDescription)
                )
            } else {
                ProgressView("Starting BlackBox…")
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

    private var preferredColorScheme: ColorScheme {
        AppTheme.preferredColorScheme(for: appearance)
    }
}
