import Foundation
import GRDB

nonisolated struct EditedClip: Codable, Identifiable, Sendable {
    var id: String = UUID().uuidString
    var sourceSessionIds: String // JSON array
    var sourceChunkIds: String // JSON array
    var filePath: String
    var clipType: String // "trimmed" or "merged"
    var startTime: Date
    var endTime: Date
    var durationSeconds: Double
    var fileSizeBytes: Int64
    var codec: String
    var resolution: String
    var createdAt: Date = Date()
    /// A merged clip's parts as JSON (`MergedClipSummary`); `nil` for other clips and for
    /// clips merged before this was recorded.
    var mergeParts: String? = nil
    var isProtected: Bool? = nil
    var sourceRole: TripVideoRole? = nil
}

nonisolated extension EditedClip: FetchableRecord, PersistableRecord {
    static let databaseTableName = "editedClip"
}
