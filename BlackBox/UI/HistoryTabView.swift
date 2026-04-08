import SwiftUI

struct HistoryTabView: View {
    @State private var coordinator = HistoryCoordinator()
    let container: DependencyContainer

    var body: some View {
        NavigationStack(path: $coordinator.path) {
            SessionHistoryView(onOpenSession: { sessionId in
                coordinator.showSessionDetail(sessionId: sessionId)
            })
            .navigationDestination(for: HistoryDestination.self) { destination in
                switch destination {
                case .sessionDetail(let sessionId):
                    SessionDetailView(
                        sessionId: sessionId,
                        onPlay: { id in
                            coordinator.showPlayer(sessionId: id)
                        },
                        onMerge: { id in
                            coordinator.showMerge(sessionId: id)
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
            }
        }
    }
}
