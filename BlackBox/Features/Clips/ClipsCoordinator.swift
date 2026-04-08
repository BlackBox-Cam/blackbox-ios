import Observation

@MainActor
@Observable
final class ClipsCoordinator {
    var path: [ClipsDestination] = []

    func showVideoPlayer(clipId: String) {
        path.append(.videoPlayer(clipId: clipId))
    }
}
