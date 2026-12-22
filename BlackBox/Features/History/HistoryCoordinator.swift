import Observation

@MainActor
@Observable
final class HistoryCoordinator {
    var path: [HistoryDestination] = []
    var sheet: HistorySheet?
    var mergeFlow: MergeFlowRequest?

    func showSessionDetail(sessionId: String) {
        path.append(.sessionDetail(sessionId: sessionId))
    }

    func showPlayer(sessionId: String) {
        path.append(.videoPlayer(sessionId: sessionId))
    }

    func showTrim(sessionId: String, role: TripVideoRole = .single) {
        sheet = .trim(sessionId: sessionId, role: role)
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
