import SwiftUI

struct ClipsTabView: View {
    let container: DependencyContainer
    @State private var coordinator = ClipsCoordinator()

    var body: some View {
        NavigationStack(path: $coordinator.path) {
            SavedClipsView(
                viewModel: container.makeSavedClipsViewModel(),
                clipsLibraryRefreshController: container.clipsLibraryRefreshController,
                onOpenClip: { clip in
                    coordinator.showVideoPlayer(clipId: clip.id)
                }
            )
            .navigationDestination(for: ClipsDestination.self) { destination in
                switch destination {
                case .videoPlayer(let clipId):
                    VideoPlayerView(
                        viewModel: container.makeVideoPlayerViewModel(clipId: clipId)
                    )
                }
            }
        }
    }
}
