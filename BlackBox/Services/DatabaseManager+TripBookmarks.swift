import Foundation
import GRDB

nonisolated extension DatabaseManager {
    private static var bookmarkKind: String { "BlackBox.tripBookmark" }

    func saveBookmark(_ bookmark: TripBookmark) async throws {
        try await dbQueue.write { [locationCipher] db in
            try Self.requireMediaOwner(bookmark.sessionID, in: db)
            let mode = try String.fetchOne(db, sql: "SELECT recordingMode FROM session WHERE id = ?",
                                          arguments: [bookmark.sessionID])
            guard mode == TripRecordingMode.video.rawValue else { throw TripMediaError.ownerUnavailable }
            try Self.insertBookmark(bookmark, using: locationCipher, in: db)
        }
    }

    static func insertBookmark(_ bookmark: TripBookmark, using locationCipher: LocationPayloadCipher, in db: Database) throws {
        let id = bookmark.id.uuidString
        let payload = try bookmark.position.map {
            try locationCipher.seal(
                JSONEncoder().encode($0), recordKind: Self.bookmarkKind,
                identity: [bookmark.sessionID, id]
            )
        }
        try db.execute(sql: """
            INSERT INTO tripBookmark (id, sessionId, timestamp, origin, position) VALUES (?, ?, ?, ?, ?)
            ON CONFLICT(id) DO NOTHING
            """, arguments: [id, bookmark.sessionID, bookmark.timestamp, bookmark.origin.rawValue, payload])
    }

    func fetchBookmarks(sessionID: String) async throws -> [TripBookmark] {
        try await dbQueue.read { [locationCipher] db in
            let rows = try Row.fetchAll(db, sql: """
                SELECT * FROM tripBookmark WHERE sessionId = ?
                AND sessionId NOT IN (SELECT sessionId FROM tripDeletion) ORDER BY timestamp, id
                """, arguments: [sessionID])
            return try rows.map { row in
                let id: String = row["id"]
                guard let uuid = UUID(uuidString: id), let origin = TripBookmark.Origin(rawValue: row["origin"])
                else { throw TripMediaError.staleAttempt }
                let payload: Data? = row["position"]
                let position = try payload.map {
                    let bytes = try locationCipher.open($0, recordKind: Self.bookmarkKind, identity: [sessionID, id])
                    return try JSONDecoder().decode(TripBookmark.Position.self, from: bytes)
                }
                return TripBookmark(id: uuid, sessionID: sessionID, timestamp: row["timestamp"], origin: origin, position: position)
            }
        }
    }

    func deleteBookmark(_ bookmark: TripBookmark) async throws {
        try await dbQueue.write { db in
            try db.execute(sql: "DELETE FROM tripBookmark WHERE id = ? AND sessionId = ?",
                           arguments: [bookmark.id.uuidString, bookmark.sessionID])
        }
    }

    func setClipProtection(id: String, protected: Bool) async throws {
        try await dbQueue.write { db in
            try db.execute(sql: "UPDATE editedClip SET isProtected = ? WHERE id = ?", arguments: [protected, id])
            guard db.changesCount == 1 else { throw TripMediaError.staleAttempt }
        }
    }
}
