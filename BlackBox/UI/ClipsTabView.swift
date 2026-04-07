import SwiftUI

struct ClipsTabView: View {
    let container: DependencyContainer

    var body: some View {
        NavigationStack {
            SavedClipsView(viewModel: container.makeSavedClipsViewModel())
        }
    }
}
