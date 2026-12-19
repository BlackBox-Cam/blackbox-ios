//
//  BlackBoxApp.swift
//  BlackBox
//
//  Created by Alexander Boakye on 01/04/2026.
//

import SwiftUI

@main
struct BlackBoxApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @AppStorage("appearance") private var appearance = AppTheme.defaultAppearance
    @AppStorage("hasCompletedFirstRun") private var hasCompletedFirstRun = false
    private var launcher: AppLauncher { appDelegate.launcher }

    var body: some Scene {
        WindowGroup {
            ZStack {
                if let container = launcher.container {
                    if hasCompletedFirstRun {
                        MainTabView(container: container)
                            .transition(.opacity)
                    } else {
                        FirstRunView(locationService: container.locationService) {
                            hasCompletedFirstRun = true
                        }
                        .transition(.opacity)
                    }
                } else {
                    LaunchView(
                        step: launcher.currentStep,
                        isFailed: launcher.isFailed,
                        failureDetail: launcher.failureDetail,
                        onRetry: { Task { await launcher.start() } }
                    )
                    .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.3), value: launcher.container == nil)
            .preferredColorScheme(AppTheme.preferredColorScheme(for: appearance))
            .task { await launcher.start() }
        }
    }
}
