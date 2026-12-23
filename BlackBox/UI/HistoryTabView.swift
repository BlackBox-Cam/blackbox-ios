import SwiftUI

struct HistoryTabView: View {
    @State private var coordinator = HistoryCoordinator()
    @State private var historyRevision = 0
    @State private var shareConfirmationItem: ShareConfirmationItem?
    @State private var shareErrorMessage: String?
    let container: DependencyContainer
    let onReuse: (PlannedTrip) -> Void
    let onSavedRoutes: () -> Void

    var body: some View {
        NavigationStack(path: $coordinator.path) {
            SessionHistoryView(
                viewModel: container.makeSessionHistoryViewModel(),
                settings: container.appSettings,
                onOpenSession: { sessionId in
                    coordinator.showSessionDetail(sessionId: sessionId)
                },
                onSavedRoutes: onSavedRoutes
            )
            .id(historyRevision)
            .navigationDestination(for: HistoryDestination.self) { destination in
                switch destination {
                case .sessionDetail(let sessionId):
                    SessionDetailView(
                        viewModel: container.makeSessionDetailViewModel(sessionId: sessionId),
                        onPlay: { id in
                            coordinator.showPlayer(sessionId: id)
                        },
                        onPlayView: { role in
                            coordinator.showPlayer(sessionId: sessionId, role: role)
                        },
                        onBookmark: { time in
                            coordinator.showPlayer(sessionId: sessionId, bookmarkTime: time)
                        },
                        onSaveClip: { bookmark, role in
                            coordinator.showTrim(sessionId: sessionId, role: role, bookmarkTime: bookmark.timestamp)
                        },
                        onPlayFrom: { time, role in
                            coordinator.showPlayer(sessionId: sessionId, bookmarkTime: time, role: role)
                        },
                        onShare: { item in
                            shareConfirmationItem = item
                        },
                        onMerge: { id in
                            coordinator.showMerge(sessionId: id)
                        },
                        onDelete: {
                            historyRevision += 1
                            coordinator.popToRoot()
                        },
                        onReuse: onReuse
                    )
                case .videoPlayer(let sessionId, let bookmarkTime, let role):
                    VideoPlayerView(
                        viewModel: container.makeVideoPlayerViewModel(sessionId: sessionId, bookmarkTime: bookmarkTime, role: role),
                        onTrimCamera: { role, bookmarkTime in
                            coordinator.showTrim(sessionId: sessionId, role: role, bookmarkTime: bookmarkTime)
                        },
                        onMerge: {
                            coordinator.showMerge(sessionId: sessionId)
                        },
                        onShare: { item in
                            shareConfirmationItem = item
                        }
                    )
                case .clipPlayer(let clipId, let mergeSummary, let justSaved):
                    VideoPlayerView(
                        viewModel: container.makeVideoPlayerViewModel(clipId: clipId),
                        onTrim: {
                            coordinator.showTrim(clipId: clipId)
                        },
                        onShare: { item in
                            shareConfirmationItem = item
                        },
                        mergeSummary: mergeSummary,
                        justSaved: justSaved,
                        onDeleted: {
                            coordinator.closeDeletedClip()
                        }
                    )
                }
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
        .sheet(item: $coordinator.sheet) { sheet in
            switch sheet {
            case .trim(let sessionId, let role, let bookmarkTime):
                TrimView(
                    viewModel: container.makeTrimViewModel(sessionId: sessionId, role: role, bookmarkTime: bookmarkTime),
                    onSavedBookmark: { coordinator.showSavedBookmarkClip(id: $0) }
                )
            case .trimClip(let clipId):
                TrimView(
                    viewModel: container.makeTrimViewModel(clipId: clipId)
                )
            }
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
                        do {
                            try await container.shareService.exportToFiles(
                                item: item,
                                database: container.database,
                                videoEditorService: container.videoEditorService
                            )
                        } catch {
                            shareErrorMessage = error.localizedDescription
                        }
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

private extension HistoryTabView {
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
