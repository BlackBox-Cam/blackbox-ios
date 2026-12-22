import Foundation
import GRDB

nonisolated extension DatabaseManager {
    private static var suggestionKind: String { "BlackBox.tripIncidentSuggestion" }

    func saveIncidentSuggestion(_ suggestion: TripIncidentSuggestion) async throws {
        try await dbQueue.write { [locationCipher] db in
            try Self.requireMediaOwner(suggestion.sessionID, in: db)
            let recording = try Bool.fetchOne(db, sql: """
                SELECT recordingMode = ? AND status = 'active' FROM session WHERE id = ?
                """, arguments: [TripRecordingMode.video.rawValue, suggestion.sessionID])
            guard recording == true else { return }
            let count = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM tripIncidentSuggestion WHERE sessionId = ?",
                                         arguments: [suggestion.sessionID]) ?? 0
            guard count < 120 else { return }

            let id = suggestion.id.uuidString
            let payload = try suggestion.position.map {
                try locationCipher.seal(JSONEncoder().encode($0), recordKind: Self.suggestionKind,
                                        identity: [suggestion.sessionID, id])
            }
            try db.execute(sql: """
                INSERT INTO tripIncidentSuggestion (id, sessionId, timestamp, kind, state, position)
                VALUES (?, ?, ?, ?, 'pending', ?) ON CONFLICT(id) DO NOTHING
                """, arguments: [id, suggestion.sessionID, suggestion.timestamp, suggestion.kind.rawValue, payload])
        }
    }

    func fetchIncidentSuggestions(sessionID: String) async throws -> [TripIncidentSuggestion] {
        try await dbQueue.read { [locationCipher] db in
            try Row.fetchAll(db, sql: """
                SELECT * FROM tripIncidentSuggestion WHERE sessionId = ? AND state = 'pending'
                AND sessionId NOT IN (SELECT sessionId FROM tripDeletion) ORDER BY timestamp, id
                """, arguments: [sessionID])
                .map { try Self.decodeSuggestion($0, using: locationCipher) }
        }
    }

    func resolveIncidentSuggestion(_ suggestion: TripIncidentSuggestion, keep: Bool) async throws {
        try await dbQueue.write { [locationCipher] db in
            try Self.requireMediaOwner(suggestion.sessionID, in: db)
            let id = suggestion.id.uuidString
            guard let row = try Row.fetchOne(db, sql: """
                SELECT * FROM tripIncidentSuggestion WHERE id = ? AND sessionId = ? AND state = 'pending'
                """, arguments: [id, suggestion.sessionID]) else { return }
            if keep {
                let stored = try Self.decodeSuggestion(row, using: locationCipher)
                try Self.insertBookmark(stored.bookmark, using: locationCipher, in: db)
            }
            try db.execute(sql: "UPDATE tripIncidentSuggestion SET state = ?, position = NULL WHERE id = ?",
                           arguments: [keep ? "kept" : "dismissed", id])
        }
    }

    private static func decodeSuggestion(_ row: Row, using cipher: LocationPayloadCipher) throws -> TripIncidentSuggestion {
        let id: String = row["id"]
        let sessionID: String = row["sessionId"]
        guard let uuid = UUID(uuidString: id), let kind = TripIncidentSuggestion.Kind(rawValue: row["kind"]) else {
            throw TripMediaError.staleAttempt
        }
        let payload: Data? = row["position"]
        let position = try payload.map {
            let bytes = try cipher.open($0, recordKind: suggestionKind, identity: [sessionID, id])
            return try JSONDecoder().decode(TripBookmark.Position.self, from: bytes)
        }
        return TripIncidentSuggestion(id: uuid, sessionID: sessionID, timestamp: row["timestamp"],
                                      kind: kind, position: position)
    }
}
