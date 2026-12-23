import Foundation

/// Maps between the trip's recording clock and one camera view's playback clock.
struct PlaybackTimeline: Equatable {
    struct Segment: Equatable {
        let recordedStart: Date
        let recordedDuration: Double
        let offset: Double
        let duration: Double

        var recordedEnd: Date { recordedStart.addingTimeInterval(recordedDuration) }
    }

    let segments: [Segment]
    private let hasMeasuredDurations: Bool

    init(chunks: [VideoChunk], role: TripVideoRole = .single) {
        var offset = 0.0
        let selected = chunks.filter { $0.role == role && $0.endTime > $0.startTime }
        hasMeasuredDurations = !selected.isEmpty && selected.allSatisfy { Self.measuredDuration($0) != nil }
        segments = selected.sorted { ($0.startTime, $0.id) < ($1.startTime, $1.id) }.map { chunk in
            let recordedDuration = chunk.endTime.timeIntervalSince(chunk.startTime)
            let duration = Self.measuredDuration(chunk) ?? recordedDuration
            defer { offset += duration }
            return Segment(
                recordedStart: chunk.startTime, recordedDuration: recordedDuration,
                offset: offset, duration: duration
            )
        }
    }

    init(recordedStart: Date, duration: Double) {
        hasMeasuredDurations = false
        let duration = duration.isFinite ? max(duration, 0) : 0
        segments = duration > 0
            ? [Segment(recordedStart: recordedStart, recordedDuration: duration, offset: 0, duration: duration)]
            : []
    }

    init(ranges: [Range<Date>]) {
        hasMeasuredDurations = false
        var offset = 0.0
        segments = ranges.compactMap { range in
            let duration = range.upperBound.timeIntervalSince(range.lowerBound)
            guard duration > 0 else { return nil }
            defer { offset += duration }
            return Segment(recordedStart: range.lowerBound, recordedDuration: duration, offset: offset, duration: duration)
        }
    }

    private static func measuredDuration(_ chunk: VideoChunk) -> Double? {
        guard let duration = chunk.playableDuration, duration.isFinite, duration > 0 else { return nil }
        return duration
    }

    var recordedDuration: Double {
        segments.reduce(0) { $0 + $1.recordedDuration }
    }

    private var mediaDuration: Double {
        segments.last.map { $0.offset + $0.duration } ?? 0
    }

    var segmentBoundaryFractions: [Double] {
        let total = mediaDuration
        guard total > 0 else { return [] }
        return segments.dropFirst().map { $0.offset / total }
    }

    func recordedDate(
        atPlaybackSeconds seconds: Double, playbackDuration: Double, preferPreviousAtBoundary: Bool = false
    ) -> Date? {
        guard seconds.isFinite, let first = segments.first else { return nil }
        let position = min(max(seconds * scale(playbackDuration), 0), mediaDuration)
        let segment = segments.last { preferPreviousAtBoundary ? $0.offset < position : $0.offset <= position } ?? first
        let fraction = min((position - segment.offset) / segment.duration, 1)
        return segment.recordedStart.addingTimeInterval(segment.recordedDuration * fraction)
    }

    /// Returns nil in a pause, missing chunk, or uncovered camera interval.
    func playbackSeconds(atRecordedDate date: Date, playbackDuration: Double) -> Double? {
        let matching = segments.last { date.timeIntervalSince($0.recordedStart) >= 0 && date < $0.recordedEnd }
        guard let segment = matching ?? segments.last.flatMap({ $0.recordedEnd == date ? $0 : nil })
        else { return nil }
        let fraction = date.timeIntervalSince(segment.recordedStart) / segment.recordedDuration
        return (segment.offset + fraction * segment.duration) / scale(playbackDuration)
    }

    func bookmarkExcerpt(at date: Date, playbackDuration: Double) -> ClosedRange<Double>? {
        guard playbackDuration.isFinite, playbackDuration > 0,
              playbackSeconds(atRecordedDate: date, playbackDuration: playbackDuration) != nil else { return nil }
        let excerpt = TripBookmark.excerptWindow(at: date)
        let windows = segments.compactMap { segment -> ClosedRange<Double>? in
            let start = max(excerpt.lowerBound, segment.recordedStart)
            let end = min(excerpt.upperBound, segment.recordedEnd)
            guard end > start else { return nil }
            let factor = segment.duration / segment.recordedDuration
            let a = segment.offset + start.timeIntervalSince(segment.recordedStart) * factor
            let b = segment.offset + end.timeIntervalSince(segment.recordedStart) * factor
            return a...b
        }
        guard let a = windows.first?.lowerBound, let b = windows.last?.upperBound else { return nil }
        let playbackScale = scale(playbackDuration)
        let start = a / playbackScale
        let end = min(b / playbackScale, playbackDuration)
        return end > start ? start...end : nil
    }

    func includesGap(in playbackRange: ClosedRange<Double>, playbackDuration: Double) -> Bool {
        let scale = scale(playbackDuration)
        return zip(segments, segments.dropFirst()).contains { previous, next in
            let seam = next.offset / scale
            return playbackRange.lowerBound < seam && seam < playbackRange.upperBound &&
                next.recordedStart.timeIntervalSince(previous.recordedEnd) > 0.001
        }
    }

    private func scale(_ playbackDuration: Double) -> Double {
        // Legacy metadata only gives wall-clock spans. Maintain the player's existing global correction.
        guard !hasMeasuredDurations, playbackDuration.isFinite, playbackDuration > 0 else { return 1 }
        return mediaDuration / playbackDuration
    }
}
