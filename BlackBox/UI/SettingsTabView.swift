import SwiftUI

struct SettingsTabView: View {
    let container: DependencyContainer
    var onReviewKeptClips: (() -> Void)?

    var body: some View {
        NavigationStack {
            SettingsView(viewModel: container.makeSettingsViewModel(), onReviewKeptClips: onReviewKeptClips)
        }
    }
}
