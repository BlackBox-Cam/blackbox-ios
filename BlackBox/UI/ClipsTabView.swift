import SwiftUI

struct ClipsTabView: View {
    let container: DependencyContainer
    /// Bumped by Settings' "Review kept clips": shows the Kept filter.
    var keptClipsRequest = 0
    @State private var coordinator = ClipsCoordinator()
    @State private var shareConfirmationItem: ShareConfirmationItem?
    @State private var shareErrorMessage: String?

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
                },
                onMerge: {
                    coordinator.showMerge()
                },
                keptClipsRequest: keptClipsRequest
            )
            .navigationDestination(for: ClipsDestination.self) { destination in
                switch destination {
                case .videoPlayer(let clipId, let mergeSummary):
                    VideoPlayerView(
                        viewModel: container.makeVideoPlayerViewModel(clipId: clipId),
                        onTrim: {
                            coordinator.showTrim(clipId: clipId)
                        },
                        onShare: { item in
                            shareConfirmationItem = item
                        },
                        mergeSummary: mergeSummary,
                        onDeleted: {
                            coordinator.closeDeletedClip()
                        }
                    )
                }
            }
        }
        .sheet(item: $coordinator.sheet) { sheet in
            switch sheet {
            case .trim(let clipId):
                TrimView(viewModel: container.makeTrimViewModel(clipId: clipId))
            }
        }
        .fullScreenCover(item: $coordinator.mergeFlow) { request in
            MergeFlowView(
                viewModel: container.makeMergeFlowViewModel(preselectedSessionId: request.preselectedSessionId),
                onClose: { coordinator.mergeFlow = nil },
                onOpenClip: { clipId, summary in
                    coordinator.showMergedClip(clipId: clipId, summary: summary)
                }
            )
        }
        .sheet(item: $shareConfirmationItem) { item in
            ShareConfirmationView(
                item: item,
                thumbnailStore: container.thumbnailStore,
                onShare: {
                    shareConfirmationItem = nil
                    Task {
                        do {
                            try await container.shareService.share(
                                item: item,
                                database: container.database,
                                videoEditorService: container.videoEditorService
                            )
                        } catch {
                            shareErrorMessage = error.localizedDescription
                        }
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
        .alert("Share Failed", isPresented: shareErrorIsPresented) {
            Button("OK", role: .cancel) {
                shareErrorMessage = nil
            }
        } message: {
            Text(shareErrorMessage ?? "")
        }
    }
}

private extension ClipsTabView {
    var shareErrorIsPresented: Binding<Bool> {
        Binding(
            get: { shareErrorMessage != nil },
            set: { isPresented in
                if !isPresented {
                    shareErrorMessage = nil
                }
            }
        )
    }
}
