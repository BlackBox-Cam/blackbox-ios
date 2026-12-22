import Foundation
import GRDB

/// One recoverable file per trip and camera role. The attempt identifies its staging file.
nonisolated struct TripVideoOutput: Codable, Equatable, Sendable, FetchableRecord, PersistableRecord {
    enum State: String, Codable, Sendable {
        case pending
        case ready
        case interrupted
    }

    struct RecordedSpan: Codable, Equatable, Sendable {
        let start: Date
        let end: Date
        let chunkIDs: [String]

        var range: Range<Date> { start..<end }
    }

    static let databaseTableName = "tripVideoOutput"
    let sessionId: String
    let role: TripVideoRole
    let attemptID: UUID
    var state: State
    var recordedSpans: [RecordedSpan]? = nil

    func finalURL(in directory: URL) -> URL {
        directory.appending(path: "\(role.rawValue).mp4")
    }

    func stagingURL(in directory: URL) -> URL {
        directory.appending(path: "\(role.rawValue)-\(attemptID.uuidString).pending.mp4")
    }

    func directory(in sessionsDirectory: URL) -> URL {
        sessionsDirectory.appending(path: sessionId, directoryHint: .isDirectory)
            .appending(path: "outputs", directoryHint: .isDirectory)
    }
}
