import Foundation

/// The video files behind one merge source, in playback order, with their measured lengths.
struct MergeMedia: Hashable, Sendable {
    struct File: Hashable, Sendable {
        let url: URL
        let durationSeconds: Double
        /// The drive's video file record; `nil` for a clip's file.
        let chunkId: String?
        /// "hevc 1920x1080": parts that differ have to be converted to be joined.
        let format: String
    }

    let files: [File]
    let totalBytes: Int64

    var durationSeconds: Double {
        files.reduce(0) { $0 + $1.durationSeconds }
    }

    var formats: Set<String> {
        Set(files.map(\.format))
    }

    /// The drive's video files that overlap `range` (seconds from the start of the source).
    func chunkIds(overlapping range: ClosedRange<Double>) -> [String] {
        var offset: Double = 0
        var ids: [String] = []

        for file in files {
            let end = offset + file.durationSeconds
            if let chunkId = file.chunkId, range.lowerBound < end, range.upperBound > offset {
                ids.append(chunkId)
            }
            offset = end
        }

        return ids
    }
}
