import Observation

@MainActor
@Observable
final class HistoryCoordinator {
    var path: [HistoryDestination] = []
    var sheet: HistorySheet?

    func showSessionDetail(sessionId: String) {
        path.append(.sessionDetail(sessionId: sessionId))
    }

    func showPlayer(sessionId: String) {
        path.append(.videoPlayer(sessionId: sessionId))
    }

    func showTrim(sessionId: String) {
        sheet = .trim(sessionId: sessionId)
    }

    func showMerge(sessionId: String) {
        sheet = .merge(sessionId: sessionId)
    }

    func dismissSheet() {
        sheet = nil
    }

    func popToRoot() {
        path.removeAll()
    }
}
