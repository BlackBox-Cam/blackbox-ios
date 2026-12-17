import Foundation

/// A drive or a saved clip that can go into a merge, as the Merge list shows it.
struct MergeSource: Identifiable, Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        case drive
        case clip
    }

    let kind: Kind
    /// The session or clip id.
    let recordId: String
    let recordedStart: Date
    /// From the saved start and end times; the exact length is read from the files on Review.
    let listedDurationSeconds: Double
    let fileSizeBytes: Int64
    /// A clip's file as saved; `nil` for drives.
    let clipFilePath: String?
    /// Drives a clip was made from; a drive's own id for drives.
    let sourceSessionIds: [String]
    /// Video files a clip was made from; empty for drives (worked out from the kept range).
    let clipSourceChunkIds: [String]

    var id: String {
        switch kind {
        case .drive: "drive-\(recordId)"
        case .clip: "clip-\(recordId)"
        }
    }

    /// "Today, 08:12": named by when it was recorded, never by file name.
    var title: String {
        DisplayFormatting.dayAndTime(recordedStart)
    }

    var kindTitle: String {
        switch kind {
        case .drive: "Drive"
        case .clip: "Clip"
        }
    }

    init(session: Session) {
        kind = .drive
        recordId = session.id
        recordedStart = session.startTime
        listedDurationSeconds = max((session.endTime ?? session.startTime).timeIntervalSince(session.startTime), 0)
        fileSizeBytes = session.totalFileSizeBytes
        clipFilePath = nil
        sourceSessionIds = [session.id]
        clipSourceChunkIds = []
    }

    init(clip: EditedClip) {
        kind = .clip
        recordId = clip.id
        recordedStart = clip.startTime
        listedDurationSeconds = clip.durationSeconds
        fileSizeBytes = clip.fileSizeBytes
        clipFilePath = clip.filePath
        sourceSessionIds = Self.decodedJSONArray(clip.sourceSessionIds)
        clipSourceChunkIds = Self.decodedJSONArray(clip.sourceChunkIds)
    }

    private static func decodedJSONArray(_ json: String) -> [String] {
        (try? JSONDecoder().decode([String].self, from: Data(json.utf8))) ?? []
    }
}
