//
//  ContentView.swift
//  BlackBox
//
//  Created by Alexander Boakye on 01/04/2026.
//

import SwiftUI

struct ContentView: View {
    var body: some View {
        if let container = try? DependencyContainer() {
            MainTabView(container: container)
                .preferredColorScheme(.dark)
        } else {
            ContentUnavailableView(
                "Unable to Start",
                systemImage: "exclamationmark.triangle",
                description: Text("Preview-only container failed to initialize.")
            )
        }
    }
}

#Preview {
    ContentView()
}

