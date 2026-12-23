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
    /// Photos and short videos captured on Trip Only drives.
    var captureBytes: Int64 = 0
    /// Combined videos and clips still being written.
    var pendingBytes: Int64 = 0

    /// Drive videos, without captures or files still being made.
    var driveVideoBytes: Int64 { max(0, drivesBytes - captureBytes - pendingBytes) }
    /// Clips automatic cleanup can delete.
    var otherClipBytes: Int64 { max(0, clipsBytes - protectedClipBytes) }
}
