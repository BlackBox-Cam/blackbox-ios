import Foundation
import GRDB

/// SQLite adapter for the legacy checkpoint API. The public model remains independent of storage.
nonisolated struct EncryptedLocationCheckpoints: Sendable {
    enum MigrationError: Error {
        case invalidSchemaVersion(Int)
        case inconsistentSchema
        case unsafeJournalMode
        case verificationFailed
    }

    private let cipher: LocationCheckpointCipher

    private enum Schema {
        static let legacy = 0
        static let cleanupPending = 1
        static let ready = 2
    }

    init(queue: DatabaseQueue, keyStore: LocationEncryptionKeyStore) throws {
        let version = try queue.read { db in
            try Int.fetchOne(db, sql: "PRAGMA user_version") ?? Schema.legacy
        }

        switch version {
        case Schema.legacy:
            guard try queue.read({ try !$0.tableExists("locationCheckpoint") }) else {
                throw MigrationError.inconsistentSchema
            }
            let key = try keyStore.provisionKeyForUnencryptedStore()
            let cipher = LocationCheckpointCipher(key: key)
            self.cipher = cipher
            try migrateLegacyStore(queue)
        case Schema.cleanupPending, Schema.ready:
            let key = try keyStore.loadExistingKey()
            self.cipher = LocationCheckpointCipher(key: key)
            try queue.read { db in
                guard try !db.tableExists(LocationPoint.databaseTableName) else {
                    throw MigrationError.inconsistentSchema
                }
                if let row = try Row.fetchOne(db, sql: "SELECT * FROM locationCheckpoint LIMIT 1") {
                    _ = try checkpoint(from: row)
                }
            }
        default:
            throw MigrationError.invalidSchemaVersion(version)
        }

        // A crash after the schema transaction commits leaves cleanup pending. Retry it before
        // allowing any application reads, writes or crash recovery to proceed.
        if try queue.read({ try Int.fetchOne($0, sql: "PRAGMA user_version") }) == Schema.cleanupPending {
            try queue.writeWithoutTransaction { db in
                try db.execute(sql: "VACUUM")
                try db.execute(sql: "PRAGMA user_version = 2")
            }
        }
    }

    func save(_ point: LocationPoint, in db: Database) throws {
        try db.execute(
            sql: """
                INSERT INTO locationCheckpoint (id, sessionId, payload) VALUES (?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET sessionId = excluded.sessionId, payload = excluded.payload
                """,
            arguments: [point.id, point.sessionId, try cipher.seal(point)]
        )
    }

    func fetch(sessionId: String, in db: Database) throws -> [LocationPoint] {
        try Row.fetchAll(
            db,
            sql: "SELECT id, sessionId, payload FROM locationCheckpoint WHERE sessionId = ?",
            arguments: [sessionId]
        )
        .map(checkpoint(from:))
        .sorted { ($0.timestamp, $0.id) < ($1.timestamp, $1.id) }
    }

    private func checkpoint(from row: Row) throws -> LocationPoint {
        try cipher.open(row["payload"], id: row["id"], sessionId: row["sessionId"])
    }

    private func migrateLegacyStore(_ queue: DatabaseQueue) throws {
        try queue.writeWithoutTransaction { db in
            // Switch out of WAL before modifying the legacy store so WAL frames containing
            // legacy coordinates are checkpointed and removed by SQLite.
            guard try String.fetchOne(db, sql: "PRAGMA journal_mode = DELETE") == "delete" else {
                throw MigrationError.unsafeJournalMode
            }
            try db.execute(sql: "PRAGMA secure_delete = ON")
        }

        try queue.write { db in
            guard try Int.fetchOne(db, sql: "PRAGMA user_version") == Schema.legacy else { return }

            try db.execute(sql: """
                CREATE TABLE locationCheckpoint (
                    id TEXT PRIMARY KEY NOT NULL,
                    sessionId TEXT NOT NULL REFERENCES session(id) ON DELETE CASCADE,
                    payload BLOB NOT NULL
                );
                CREATE INDEX locationCheckpoint_sessionId ON locationCheckpoint(sessionId);
                """)

            let hasLegacyCheckpoints = try db.tableExists(LocationPoint.databaseTableName)
            guard hasLegacyCheckpoints else {
                try db.execute(sql: "PRAGMA user_version = 2")
                return
            }

            let legacy = try LocationPoint.fetchCursor(db)
            var copiedCount = 0
            while let point = try legacy.next() {
                try save(point, in: db)
                guard let row = try Row.fetchOne(
                    db,
                    sql: "SELECT id, sessionId, payload FROM locationCheckpoint WHERE id = ?",
                    arguments: [point.id]
                ), try checkpoint(from: row) == point else {
                    throw MigrationError.verificationFailed
                }
                copiedCount += 1
            }
            guard try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM locationCheckpoint") == copiedCount,
                  try Row.fetchOne(db, sql: "PRAGMA foreign_key_check(locationCheckpoint)") == nil else {
                throw MigrationError.verificationFailed
            }

            try db.execute(sql: "DROP TABLE locationPoint")
            try db.execute(sql: "PRAGMA user_version = 1")
        }
    }
}
