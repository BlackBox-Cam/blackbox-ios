import Foundation

/// What BlackBox's storage holds, for Settings' "Used" block.
struct StorageBreakdown: Equatable, Sendable {
    /// Everything, thumbnails included: what counts against the storage limit.
    let totalBytes: Int64
    /// Full drive recordings.
    let drivesBytes: Int64
    /// Trimmed and merged clips.
    let clipsBytes: Int64
    var protectedClipBytes: Int64 = 0
}
