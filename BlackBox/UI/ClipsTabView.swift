import SwiftUI

struct ClipsTabView: View {
    let container: DependencyContainer
    @State private var coordinator = ClipsCoordinator()
    @State private var shareConfirmationItem: ShareConfirmationItem?

    var body: some View {
        NavigationStack(path: $coordinator.path) {
            SavedClipsView(
                viewModel: container.makeSavedClipsViewModel(),
                clipsLibraryRefreshController: container.clipsLibraryRefreshController,
                onOpenClip: { clip in
                    coordinator.showVideoPlayer(clipId: clip.id)
                },
                onShareClip: { item in
                    shareConfirmationItem = item
                }
            )
            .navigationDestination(for: ClipsDestination.self) { destination in
                switch destination {
                case .videoPlayer(let clipId):
                    VideoPlayerView(
                        viewModel: container.makeVideoPlayerViewModel(clipId: clipId),
                        onShare: { item in
                            shareConfirmationItem = item
                        }
                    )
                }
            }
        }
        .sheet(item: $shareConfirmationItem) { item in
            ShareConfirmationView(
                item: item,
                onShare: {
                    shareConfirmationItem = nil
                    Task {
                        try? await container.shareService.share(
                            item: item,
                            database: container.database,
                            videoEditorService: container.videoEditorService
                        )
                    }
                },
                onExport: {
                    shareConfirmationItem = nil
                    Task {
                        try? await container.shareService.exportToFiles(
                            item: item,
                            database: container.database,
                            videoEditorService: container.videoEditorService
                        )
                    }
                },
                onCancel: {
                    shareConfirmationItem = nil
                }
            )
        }
    }
}
