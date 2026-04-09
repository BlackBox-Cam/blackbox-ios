import Observation

@MainActor
@Observable
final class RecordingCoordinator {
    var path: [RecordingDestination] = []
    var sheet: RecordingSheet?

    func startSession() {
        path.append(.activeSession)
    }

    func showSessionDetail(sessionId: String) {
        path.append(.sessionDetail(sessionId: sessionId))
    }

    func showSummary(sessionId: String) {
        path = [.sessionSummary(sessionId: sessionId)]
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
