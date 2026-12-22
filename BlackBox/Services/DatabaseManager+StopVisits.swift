import Foundation
import GRDB

nonisolated extension DatabaseManager {
    func saveStopVisit(_ visit: TripStopVisit, sessionID: String) async throws {
        try await dbQueue.write { [locationCipher] db in
            try Self.requireMediaOwner(sessionID, in: db)
            let stopID = visit.id.uuidString
            let payload = try locationCipher.seal(
                JSONEncoder().encode(visit), recordKind: "BlackBox.stopVisit",
                identity: [sessionID, stopID]
            )
            try db.execute(sql: """
                INSERT INTO tripStopVisit (sessionId, stopId, payload) VALUES (?, ?, ?)
                ON CONFLICT(sessionId, stopId) DO UPDATE SET payload = excluded.payload
                """, arguments: [sessionID, stopID, payload])
        }
    }

    func fetchStopVisits(sessionID: String) async throws -> [TripStopVisit] {
        try await dbQueue.read { [locationCipher] db in
            let rows = try Row.fetchAll(db, sql: """
                SELECT stopId, payload FROM tripStopVisit WHERE sessionId = ?
                AND sessionId NOT IN (SELECT sessionId FROM tripDeletion)
                """, arguments: [sessionID])
            return try rows.map { row in
                let stopID: String = row["stopId"]
                let bytes = try locationCipher.open(
                    row["payload"], recordKind: "BlackBox.stopVisit", identity: [sessionID, stopID]
                )
                return try JSONDecoder().decode(TripStopVisit.self, from: bytes)
            }
        }
    }
}
