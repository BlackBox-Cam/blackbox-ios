import Foundation
import GRDB

nonisolated extension DatabaseManager {
    func saveStopVisit(_ visit: TripStopVisit, sessionID: String) async throws {
        try await dbQueue.write { [locationCipher] db in
            try Self.requireMediaOwner(sessionID, in: db)
            guard try Bool.fetchOne(db, sql: "SELECT endTime IS NULL FROM session WHERE id = ?", arguments: [sessionID]) == true else { return }
            try Self.persistStopVisit(visit, sessionID: sessionID, using: locationCipher, in: db)
        }
    }

    func fetchStopVisits(sessionID: String) async throws -> [TripStopVisit] {
        try await dbQueue.read { [locationCipher] db in
            try Self.stopVisits(sessionID: sessionID, using: locationCipher, in: db)
        }
    }

    static func closeStopVisits(sessionID: String, at timestamp: Date, using cipher: LocationPayloadCipher, in db: Database) throws {
        for var visit in try stopVisits(sessionID: sessionID, using: cipher, in: db) where visit.isOpen {
            visit.endedAt = max(visit.arrivalTime, timestamp)
            try persistStopVisit(visit, sessionID: sessionID, using: cipher, in: db)
        }
    }

    private static func persistStopVisit(_ visit: TripStopVisit, sessionID: String, using cipher: LocationPayloadCipher, in db: Database) throws {
        let stopID = visit.id.uuidString
        let payload = try cipher.seal(
            JSONEncoder().encode(visit), recordKind: "BlackBox.stopVisit", identity: [sessionID, stopID]
        )
        try db.execute(sql: """
            INSERT INTO tripStopVisit (sessionId, stopId, payload) VALUES (?, ?, ?)
            ON CONFLICT(sessionId, stopId) DO UPDATE SET payload = excluded.payload
            """, arguments: [sessionID, stopID, payload])
    }

    private static func stopVisits(sessionID: String, using cipher: LocationPayloadCipher, in db: Database) throws -> [TripStopVisit] {
        let rows = try Row.fetchAll(db, sql: """
            SELECT stopId, payload FROM tripStopVisit WHERE sessionId = ?
            AND sessionId NOT IN (SELECT sessionId FROM tripDeletion)
            """, arguments: [sessionID])
        return try rows.map { row in
            let stopID: String = row["stopId"]
            let bytes = try cipher.open(
                row["payload"], recordKind: "BlackBox.stopVisit", identity: [sessionID, stopID]
            )
            return try JSONDecoder().decode(TripStopVisit.self, from: bytes)
        }
    }
}
