import Foundation

/// A stretch of one video file to put into a merge: from `startSeconds` into the file, for
/// `durationSeconds`.
nonisolated struct MergeSegment: Hashable, Sendable {
    let url: URL
    let startSeconds: Double
    let durationSeconds: Double
}
