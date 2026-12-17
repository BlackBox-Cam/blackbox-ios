import CryptoKit
import Foundation
import GRDB

nonisolated struct EncryptedTripTraces: Sendable {
    enum StoreError: Error {
        case invalidBatch
        case conflictingBatch
        case invalidSequence
    }

    private static let recordKind = "BlackBox.tripTraceBatch"
    private let cipher: LocationPayloadCipher

    init(key: SymmetricKey) {
        self.cipher = LocationPayloadCipher(key: key)
    }

    func save(_ batch: TripTraceBatch, in db: Database) throws {
        guard batch.sequence >= 0, !batch.fixes.isEmpty,
              batch.fixes.count <= TripTraceBatch.maximumFixCount,
              zip(batch.fixes, batch.fixes.dropFirst()).allSatisfy({ $0.timestamp < $1.timestamp })
        else { throw StoreError.invalidBatch }

        if let row = try Row.fetchOne(
            db,
            sql: "SELECT sequence, payload FROM tripTraceBatch WHERE sessionId = ? AND sequence = ?",
            arguments: [batch.sessionID, batch.sequence]
        ) {
            guard try decode(row, sessionID: batch.sessionID) == batch else {
                throw StoreError.conflictingBatch
            }
            return
        }

        if let previous = try lastBatch(sessionID: batch.sessionID, in: db) {
            guard batch.sequence > previous.sequence, batch.sequence - previous.sequence == 1,
                  let end = previous.fixes.last?.timestamp, let start = batch.fixes.first?.timestamp,
                  end < start
            else { throw StoreError.invalidSequence }
        } else if batch.sequence != 0 {
            throw StoreError.invalidSequence
        }

        let plaintext = try JSONEncoder().encode(batch.fixes)
        let payload = try cipher.seal(
            plaintext, recordKind: Self.recordKind, identity: [batch.sessionID, String(batch.sequence)]
        )
        try db.execute(
            sql: "INSERT INTO tripTraceBatch (sessionId, sequence, payload) VALUES (?, ?, ?)",
            arguments: [batch.sessionID, batch.sequence, payload]
        )
    }

    func fetch(sessionID: String, in db: Database) throws -> [TripTraceBatch] {
        try Row.fetchAll(
            db,
            sql: "SELECT sequence, payload FROM tripTraceBatch WHERE sessionId = ? ORDER BY sequence",
            arguments: [sessionID]
        ).map { try decode($0, sessionID: sessionID) }
    }

    func distance(sessionID: String, in db: Database) throws -> TripDistanceAccumulator {
        let cursor = try Row.fetchCursor(
            db,
            sql: "SELECT sequence, payload FROM tripTraceBatch WHERE sessionId = ? ORDER BY sequence",
            arguments: [sessionID]
        )
        var accumulator = TripDistanceAccumulator()
        while let row = try cursor.next() {
            try Task.checkCancellation()
            for fix in try decode(row, sessionID: sessionID).fixes {
                accumulator.append(fix)
            }
        }
        return accumulator
    }

    private func lastBatch(sessionID: String, in db: Database) throws -> TripTraceBatch? {
        guard let row = try Row.fetchOne(
            db,
            sql: "SELECT sequence, payload FROM tripTraceBatch WHERE sessionId = ? ORDER BY sequence DESC LIMIT 1",
            arguments: [sessionID]
        ) else { return nil }
        return try decode(row, sessionID: sessionID)
    }

    private func decode(_ row: Row, sessionID: String) throws -> TripTraceBatch {
        let sequence: Int = row["sequence"]
        let plaintext = try cipher.open(
            row["payload"], recordKind: Self.recordKind, identity: [sessionID, String(sequence)]
        )
        return TripTraceBatch(
            sessionID: sessionID, sequence: sequence,
            fixes: try JSONDecoder().decode([TripTraceFix].self, from: plaintext)
        )
    }
}
