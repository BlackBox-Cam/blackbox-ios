import Foundation
import GRDB

struct VideoChunk: Codable, Identifiable, Sendable {
    var id: String = UUID().uuidString
    var sessionId: String
    var filePath: String
    var startTime: Date
    var endTime: Date
    var fileSizeBytes: Int64
    var codec: String // "hevc" or "h264"
    var storedRole: TripVideoRole? = nil
    var playableDuration: TimeInterval? = nil

    var role: TripVideoRole { storedRole ?? .single }

    var resolution: String // e.g. "1920x1080" or "1280x720"
}

nonisolated extension VideoChunk: FetchableRecord, PersistableRecord {
    static let databaseTableName = "videoChunk"
}
