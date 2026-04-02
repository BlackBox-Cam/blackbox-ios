import Foundation
import GRDB

struct Session: Codable, Identifiable, Sendable, Equatable {
    var id: String = UUID().uuidString
    var startTime: Date
    var endTime: Date?
    var status: String = "active" // "active", "paused", "completed"
    var totalDistanceMetres: Double = 0
    var averageSpeedKmh: Double = 0
    var topSpeedKmh: Double = 0
    var totalFileSizeBytes: Int64 = 0
}

nonisolated extension Session: FetchableRecord, PersistableRecord {
    static let databaseTableName = "session"
}
