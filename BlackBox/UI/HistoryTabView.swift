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
                    SessionDetailView(sessionId: sessionId, onPlay: { id in
                        coordinator.showPlayer(sessionId: id)
                    })
                case .videoPlayer(let sessionId):
                    VideoPlayerView(
                        viewModel: container.makeVideoPlayerViewModel(sessionId: sessionId),
                        onShare: {}
                    )
                }
            }
        }
    }
}
