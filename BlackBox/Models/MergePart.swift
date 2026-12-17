import Foundation

/// One source in the merge, in its place in the order, with the part of it to keep.
struct MergePart: Identifiable, Hashable, Sendable {
    let source: MergeSource
    let media: MergeMedia
    /// Seconds from the start of the source.
    var trimStart: Double
    var trimEnd: Double

    init(source: MergeSource, media: MergeMedia) {
        self.source = source
        self.media = media
        trimStart = 0
        trimEnd = media.durationSeconds
    }

    var id: String { source.id }

    var fullDurationSeconds: Double {
        media.durationSeconds
    }

    var keptDurationSeconds: Double {
        max(trimEnd - trimStart, 0)
    }

    /// Ignores sub-frame differences so a reset part never reads as trimmed.
    var isTrimmed: Bool {
        trimStart > 0.05 || trimEnd < fullDurationSeconds - 0.05
    }

    /// The kept share of the files' size: close for an unconverted merge.
    var estimatedBytes: Int64 {
        guard fullDurationSeconds > 0 else { return 0 }
        return Int64(Double(media.totalBytes) * keptDurationSeconds / fullDurationSeconds)
    }

    /// The real-world time the kept part starts.
    var keptRecordedStart: Date {
        source.recordedStart.addingTimeInterval(trimStart)
    }

    var keptRecordedEnd: Date {
        source.recordedStart.addingTimeInterval(trimEnd)
    }

    /// Video files the kept part comes from, for the new clip's record.
    var keptChunkIds: [String] {
        switch source.kind {
        case .drive: media.chunkIds(overlapping: trimStart...max(trimEnd, trimStart))
        case .clip: source.clipSourceChunkIds
        }
    }

    /// The stretches of each file to join, in order.
    var segments: [MergeSegment] {
        var offset: Double = 0
        var segments: [MergeSegment] = []

        for file in media.files {
            let start = max(trimStart, offset)
            let end = min(trimEnd, offset + file.durationSeconds)
            if end - start > 0.01 {
                segments.append(MergeSegment(url: file.url, startSeconds: start - offset, durationSeconds: end - start))
            }
            offset += file.durationSeconds
        }

        return segments
    }
}
