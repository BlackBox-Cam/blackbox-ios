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
    var recordingMode: TripRecordingMode = .video
    var startReason: TripStartReason?
    var stopReason: TripStopReason?
    var activeDurationSeconds: TimeInterval?
    var lastRecordedAt: Date?
    var traceIncomplete: Bool?
    var videoOverlayIncomplete: Bool?
    var videoLocationEnabled: Bool?
    var distanceCoverage: TripDistance.Coverage?
    var usesDualCamera: Bool?

    func duration(asOf now: Date = .now) -> TimeInterval {
        max(0, activeDurationSeconds ?? (endTime ?? now).timeIntervalSince(startTime))
    }
}

nonisolated extension Session: FetchableRecord, PersistableRecord {
    static let databaseTableName = "session"
}
