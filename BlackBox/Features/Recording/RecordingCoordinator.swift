import Foundation
import Observation

@MainActor
@Observable
final class RecordingCoordinator {
    var path: [RecordingDestination] = []
    var sheet: RecordingSheet?
    var mergeFlow: MergeFlowRequest?

    func startSession(dualCamera: Bool = false) {
        path.append(.activeSession(planID: nil, reason: .manual, dualCamera: dualCamera))
    }

    func showTrackingTrip() {
        path.append(.trackingTrip(planID: nil))
    }

    func showPlanner() {
        path.append(.plannedTrip)
    }

    func startPlannedTrip(_ plan: PlannedTrip, reason: TripStartReason = .manual) {
        switch plan.requestedMode {
        case .video: path.append(.activeSession(planID: plan.id, reason: reason, dualCamera: plan.usesDualCamera == true))
        case .noMedia: path.append(.trackingTrip(planID: plan.id))
        }
    }

    func showSessionDetail(sessionId: String) {
        path.append(.sessionDetail(sessionId: sessionId))
    }

    func showSummary(sessionId: String) {
        path = [.sessionSummary(sessionId: sessionId)]
    }

    func showPlayer(sessionId: String, bookmarkTime: Date? = nil, role: TripVideoRole? = nil) {
        path.append(.videoPlayer(sessionId: sessionId, bookmarkTime: bookmarkTime, role: role))
    }

    func showTrim(sessionId: String, role: TripVideoRole = .single, bookmarkTime: Date? = nil) {
        sheet = .trim(sessionId: sessionId, role: role, bookmarkTime: bookmarkTime)
    }

    func showMerge(sessionId: String) {
        mergeFlow = MergeFlowRequest(preselectedSessionId: sessionId)
    }

    /// Closes the merge flow and opens the clip it made on top of where the flow began.
    func showSavedBookmarkClip(id: String) {
        sheet = nil
        path.append(.clipPlayer(clipId: id, mergeSummary: nil, justSaved: true))
    }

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
