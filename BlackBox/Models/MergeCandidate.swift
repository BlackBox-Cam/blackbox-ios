import Foundation

struct RawSessionMergeSelection: Identifiable, Sendable, Hashable {
    let sessionId: String
    let sessionStartTime: Date
    let sessionEndTime: Date
    let selectedStartTime: Date
    let selectedEndTime: Date
    let sourceChunkIds: [String]
    let codec: String
    let resolution: String

    var id: String {
        "\(sessionId)-\(selectedStartTime.timeIntervalSinceReferenceDate)-\(selectedEndTime.timeIntervalSinceReferenceDate)"
    }

    var durationSeconds: Double {
        max(selectedEndTime.timeIntervalSince(selectedStartTime), 0)
    }

    var isWholeSession: Bool {
        selectedStartTime == sessionStartTime && selectedEndTime == sessionEndTime
    }
}

enum MergeCandidate: Identifiable, Sendable, Hashable {
    case editedClip(EditedClip)
    case rawSessionRange(RawSessionMergeSelection)

    var id: String {
        switch self {
        case .editedClip(let clip):
            return "edited-\(clip.id)"
        case .rawSessionRange(let selection):
            return "raw-\(selection.id)"
        }
    }

    var sourceSessionIds: [String] {
        switch self {
        case .editedClip(let clip):
            return decodeJSONArray(clip.sourceSessionIds)
        case .rawSessionRange(let selection):
            return [selection.sessionId]
        }
    }

    var sourceChunkIds: [String] {
        switch self {
        case .editedClip(let clip):
            return decodeJSONArray(clip.sourceChunkIds)
        case .rawSessionRange(let selection):
            return selection.sourceChunkIds
        }
    }

    var startTime: Date {
        switch self {
        case .editedClip(let clip):
            return clip.startTime
        case .rawSessionRange(let selection):
            return selection.selectedStartTime
        }
    }

    var endTime: Date {
        switch self {
        case .editedClip(let clip):
            return clip.endTime
        case .rawSessionRange(let selection):
            return selection.selectedEndTime
        }
    }

    var durationSeconds: Double {
        switch self {
        case .editedClip(let clip):
            return clip.durationSeconds
        case .rawSessionRange(let selection):
            return selection.durationSeconds
        }
    }

    var codec: String {
        switch self {
        case .editedClip(let clip):
            return clip.codec
        case .rawSessionRange(let selection):
            return selection.codec
        }
    }

    var resolution: String {
        switch self {
        case .editedClip(let clip):
            return clip.resolution
        case .rawSessionRange(let selection):
            return selection.resolution
        }
    }

    var candidateKindTitle: String {
        switch self {
        case .editedClip:
            return "Saved Clip"
        case .rawSessionRange(let selection):
            return selection.isWholeSession ? "Whole Session" : "Session Range"
        }
    }

    private func decodeJSONArray(_ json: String) -> [String] {
        guard let data = json.data(using: .utf8),
              let values = try? JSONDecoder().decode([String].self, from: data) else {
            return []
        }
        return values
    }
}

extension MergeCandidate {
    static func == (lhs: MergeCandidate, rhs: MergeCandidate) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

struct MergeDraft: Identifiable, Sendable, Hashable {
    let id: String
    let candidates: [MergeCandidate]

    init(id: String = UUID().uuidString, candidates: [MergeCandidate]) {
        self.id = id
        self.candidates = candidates
    }
}
