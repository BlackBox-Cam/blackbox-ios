import Foundation

/// A sweep across the recorded trip clock. Empty intervals are omitted from playback.
struct CombinedVideoCoverage {
    struct Section {
        let range: Range<Date>
        let rear: VideoChunk?
        let front: VideoChunk?
    }

    let sections: [Section]

    init(chunks: [VideoChunk]) {
        let originals = chunks.filter { ($0.role == .rear || $0.role == .front) && $0.startTime < $0.endTime }
        let boundaries = Set(originals.flatMap { [$0.startTime, $0.endTime] }).sorted()
        sections = zip(boundaries, boundaries.dropFirst()).compactMap { start, end in
            let covering = originals.filter { start.timeIntervalSince($0.startTime) >= 0 && $0.endTime.timeIntervalSince(end) >= 0 }
            let rear = covering.last { $0.role == .rear }
            let front = covering.last { $0.role == .front }
            guard rear != nil || front != nil else { return nil }
            return Section(range: start..<end, rear: rear, front: front)
        }
    }
}
