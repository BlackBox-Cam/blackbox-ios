import Foundation

/// Maps a position in played-back footage to the moment it was recorded. A drive plays its
/// segments back to back, so time spent paused between segments is skipped.
struct PlaybackTimeline: Equatable {
    struct Segment: Equatable {
        /// When this segment's recording began.
        let recordedStart: Date
        /// Where it begins in playback, in seconds.
        let offset: Double
        let duration: Double
    }

    let segments: [Segment]

    /// A drive: one segment per video chunk, in recording order.
    init(chunks: [VideoChunk]) {
        var offset = 0.0
        segments = chunks
            .sorted { $0.startTime < $1.startTime }
            .map { chunk in
                let duration = max(chunk.endTime.timeIntervalSince(chunk.startTime), 0)
                defer { offset += duration }
                return Segment(recordedStart: chunk.startTime, offset: offset, duration: duration)
            }
    }

    /// A trimmed clip: one continuous stretch of a drive.
    init(recordedStart: Date, duration: Double) {
        segments = [Segment(recordedStart: recordedStart, offset: 0, duration: max(duration, 0))]
    }

    /// Total recorded length, by the segments' own start and end times.
    var recordedDuration: Double {
        segments.last.map { $0.offset + $0.duration } ?? 0
    }

    /// Where each segment after the first starts, as a fraction of the whole (scrubber marks).
    var segmentBoundaryFractions: [Double] {
        let total = recordedDuration
        guard total > 0 else { return [] }
        return segments.dropFirst().map { $0.offset / total }
    }

    /// When the frame `seconds` into playback was recorded. Video files can run a fraction of a
    /// second longer or shorter than their recorded times, so the position is scaled by
    /// `playbackDuration` to keep the ends aligned.
    func recordedDate(atPlaybackSeconds seconds: Double, playbackDuration: Double) -> Date? {
        let total = recordedDuration
        guard !segments.isEmpty, total > 0 else { return nil }

        let scale = playbackDuration > 0 ? total / playbackDuration : 1
        let position = min(max(seconds * scale, 0), total)
        let segment = segments.last { $0.offset <= position } ?? segments[0]
        return segment.recordedStart.addingTimeInterval(min(position - segment.offset, segment.duration))
    }
}
