import Observation

@MainActor
@Observable
final class ClipsCoordinator {
    var path: [ClipsDestination] = []
    var mergeFlow: MergeFlowRequest?
    var sheet: ClipsSheet?

    func showVideoPlayer(clipId: String, mergeSummary: MergedClipSummary? = nil) {
        path.append(.videoPlayer(clipId: clipId, mergeSummary: mergeSummary))
    }

    func showTrim(clipId: String) {
        sheet = .trim(clipId: clipId)
    }

    /// Leaves a clip's player after the clip was deleted.
    func closeDeletedClip() {
        if !path.isEmpty {
            path.removeLast()
        }
    }

    func showMerge() {
        mergeFlow = MergeFlowRequest()
    }

    /// Closes the merge flow and opens the clip it made.
    func showMergedClip(clipId: String, summary: MergedClipSummary) {
        mergeFlow = nil
        path = [.videoPlayer(clipId: clipId, mergeSummary: summary)]
    }
}
