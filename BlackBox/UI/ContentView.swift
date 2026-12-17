//
//  ContentView.swift
//  BlackBox
//
//  Created by Alexander Boakye on 01/04/2026.
//

import SwiftUI

struct ContentView: View {
    @AppStorage("appearance") private var appearance = AppTheme.defaultAppearance

    var body: some View {
        if let container = try? DependencyContainer() {
            MainTabView(container: container)
                .preferredColorScheme(preferredColorScheme)
        } else {
            ContentUnavailableView(
                "Unable to Start",
                systemImage: "exclamationmark.triangle",
                description: Text("Preview-only container failed to initialize.")
            )
        }
    }

    private var preferredColorScheme: ColorScheme? {
        AppTheme.preferredColorScheme(for: appearance)
    }
}

#Preview {
    ContentView()
}
