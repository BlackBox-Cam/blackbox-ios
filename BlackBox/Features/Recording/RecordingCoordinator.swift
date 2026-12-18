import Observation

@MainActor
@Observable
final class RecordingCoordinator {
    var path: [RecordingDestination] = []
    var sheet: RecordingSheet?
    var mergeFlow: MergeFlowRequest?

    func startSession() {
        path.append(.activeSession)
    }

    func showTrackingTrip() {
        path.append(.trackingTrip)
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
        mergeFlow = MergeFlowRequest(preselectedSessionId: sessionId)
    }

    /// Closes the merge flow and opens the clip it made on top of where the flow began.
    func showMergedClip(clipId: String, summary: MergedClipSummary) {
        mergeFlow = nil
        path.append(.clipPlayer(clipId: clipId, mergeSummary: summary))
    }

    func showTrim(clipId: String) {
        sheet = .trimClip(clipId: clipId)
    }

    /// Leaves a clip's player after the clip was deleted.
    func closeDeletedClip() {
        if !path.isEmpty {
            path.removeLast()
        }
    }

    func dismissSheet() {
        sheet = nil
    }

    func popToRoot() {
        path.removeAll()
    }
}
