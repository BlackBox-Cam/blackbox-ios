import SwiftUI

struct SettingsTabView: View {
    let container: DependencyContainer

    var body: some View {
        NavigationStack {
            SettingsView(viewModel: container.makeSettingsViewModel())
        }
    }
}
