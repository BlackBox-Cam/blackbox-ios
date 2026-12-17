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
    @State private var launcher = AppLauncher()

    var body: some Scene {
        WindowGroup {
            ZStack {
                if let container = launcher.container {
                    MainTabView(container: container)
                        .transition(.opacity)
                } else {
                    LaunchView(
                        step: launcher.currentStep,
                        isFailed: launcher.isFailed,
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
