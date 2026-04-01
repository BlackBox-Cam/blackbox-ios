import Foundation
import GRDB

struct EditedClip: Codable, Identifiable, Sendable {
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
}

nonisolated extension EditedClip: FetchableRecord, PersistableRecord {
    static let databaseTableName = "editedClip"
}
