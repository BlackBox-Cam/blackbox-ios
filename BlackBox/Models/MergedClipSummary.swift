import Foundation

/// What a merge was made from, shown on the new clip as it opens: "Made from 3 parts".
struct MergedClipSummary: Codable, Hashable, Sendable {
    struct Part: Codable, Hashable, Sendable, Identifiable {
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

    /// Reads the summary saved with a merged clip; `nil` when none was saved.
    init?(json: String?) {
        guard let json,
              let decoded = try? JSONDecoder().decode(MergedClipSummary.self, from: Data(json.utf8)),
              !decoded.parts.isEmpty
        else { return nil }
        self = decoded
    }

    init(parts: [Part]) {
        self.parts = parts
    }

    /// The form saved in `EditedClip.mergeParts`.
    var json: String? {
        guard let data = try? JSONEncoder().encode(self) else { return nil }
        return String(decoding: data, as: UTF8.self)
    }
}
