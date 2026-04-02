import SwiftUI

struct SettingsView: View {
    var body: some View {
        Text("Settings — placeholder")
            .foregroundStyle(.secondary)
            .navigationTitle("Settings")
    }
}

#Preview {
    NavigationStack {
        SettingsView()
    }
}

