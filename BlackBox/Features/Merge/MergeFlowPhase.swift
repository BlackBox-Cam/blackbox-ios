import Foundation

/// Where the merge itself is: still being set up, being written, or saved.
enum MergeFlowPhase: Equatable {
    case editing
    case merging
    case finished(clipId: String, summary: MergedClipSummary)
}
