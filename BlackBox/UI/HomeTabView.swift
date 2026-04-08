import SwiftUI

struct HomeTabView: View {
    @State private var coordinator = RecordingCoordinator()
    let container: DependencyContainer

    var body: some View {
        NavigationStack(path: $coordinator.path) {
            HomeView(onStartRecording: { coordinator.startSession() })
                .navigationDestination(for: RecordingDestination.self) { destination in
                    switch destination {
                    case .activeSession:
                        ActiveSessionView(
                            viewModel: container.makeActiveSessionViewModel(),
                            onStopSession: { sessionId in
                            coordinator.showSummary(sessionId: sessionId)
                        }
                        )
                    case .sessionSummary(let sessionId):
                        SessionSummaryView(
                            viewModel: container.makeSessionSummaryViewModel(sessionId: sessionId),
                            onPlay: {
                                coordinator.showPlayer(sessionId: sessionId)
                            },
                            onShare: {},
                            onDismiss: {
                                coordinator.popToRoot()
                            }
                        )
                    case .videoPlayer(let sessionId):
                        VideoPlayerView(
                            viewModel: container.makeVideoPlayerViewModel(sessionId: sessionId),
                            onTrim: {
                                coordinator.showTrim(sessionId: sessionId)
                            },
                            onMerge: {
                                coordinator.showMerge(sessionId: sessionId)
                            },
                            onShare: {}
                        )
                    }
                }
        }
        .sheet(item: $coordinator.sheet) { sheet in
            switch sheet {
            case .trim(let sessionId):
                TrimView(
                    viewModel: container.makeTrimViewModel(sessionId: sessionId)
                )
            case .merge(let sessionId):
                SessionMergeEntryView(
                    viewModel: container.makeSessionMergeEntryViewModel(sessionId: sessionId)
                )
            case .shareConfirmation(let item):
                ShareConfirmationView(
                    item: item,
                    onShare: {
                        coordinator.dismissSheet()
                        container.shareService.share(fileURL: item.fileURL)
                    },
                    onExport: {
                        coordinator.dismissSheet()
                        container.shareService.exportToFiles(fileURL: item.fileURL)
                    },
                    onCancel: {
                        coordinator.dismissSheet()
                    }
                )
            }
        }
    }
}
