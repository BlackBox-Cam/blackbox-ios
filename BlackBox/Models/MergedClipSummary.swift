import Foundation

/// What a merge was made from, shown on the new clip as it opens: "Made from 3 parts".
struct MergedClipSummary: Hashable, Sendable {
    struct Part: Hashable, Sendable, Identifiable {
        /// Position in the merge, from 0; also picks the part colour.
        let index: Int
        let title: String
        let durationSeconds: Double
        let isTrimmed: Bool

        var id: Int { index }
    }

    let parts: [Part]

    var totalDurationSeconds: Double {
        parts.reduce(0) { $0 + $1.durationSeconds }
    }
}
