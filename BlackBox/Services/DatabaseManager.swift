import Foundation
import GRDB

final class DatabaseManager: DatabaseManagerProtocol, Sendable {
    let dbQueue: DatabaseQueue

    private static let requiredTables: Set<String> = [
        "session",
        "locationPoint",
        "videoChunk",
        "editedClip"
    ]

    init() throws {
        let fileManager = FileManager.default
        let appSupport = try fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )

        let dbURL = appSupport.appending(path: "blackbox.sqlite")
        dbQueue = try DatabaseQueue(path: dbURL.path(percentEncoded: false))

        if try !tablesExist() {
            try createTables()
        }
        try addMissingColumns()
    }

    /// Columns added after the first release, for databases created before them.
    private func addMissingColumns() throws {
        try dbQueue.write { db in
            let clipColumns = try db.columns(in: EditedClip.databaseTableName).map(\.name)
            if !clipColumns.contains("mergeParts") {
                try db.alter(table: EditedClip.databaseTableName) { t in
                    t.add(column: "mergeParts", .text)
                }
            }
        }
    }

    private func tablesExist() throws -> Bool {
        try dbQueue.read { db in
            for table in Self.requiredTables {
                if try !db.tableExists(table) {
                    return false
                }
            }

            return true
        }
    }

    private func createTables() throws {
        try dbQueue.write { db in
            try db.create(table: Session.databaseTableName) { t in
                t.column("id", .text).primaryKey()
                t.column("startTime", .datetime).notNull()
                t.column("endTime", .datetime)
                t.column("status", .text).notNull().defaults(to: "active")
                t.column("totalDistanceMetres", .double).notNull().defaults(to: 0)
                t.column("averageSpeedKmh", .double).notNull().defaults(to: 0)
                t.column("topSpeedKmh", .double).notNull().defaults(to: 0)
                t.column("totalFileSizeBytes", .integer).notNull().defaults(to: 0)
            }

            try db.create(table: LocationPoint.databaseTableName) { t in
                t.column("id", .text).primaryKey()
                t.column("sessionId", .text)
                    .notNull()
                    .references(Session.databaseTableName, onDelete: .cascade)
                t.column("latitude", .double).notNull()
                t.column("longitude", .double).notNull()
                t.column("altitudeMetres", .double)
                t.column("speedKmh", .double).notNull()
                t.column("accuracyMetres", .double).notNull()
                t.column("timestamp", .datetime).notNull()
                t.column("isEstimated", .boolean).notNull().defaults(to: false)
            }

            try db.create(table: VideoChunk.databaseTableName) { t in
                t.column("id", .text).primaryKey()
                t.column("sessionId", .text)
                    .notNull()
                    .references(Session.databaseTableName, onDelete: .cascade)
                t.column("filePath", .text).notNull()
                t.column("startTime", .datetime).notNull()
                t.column("endTime", .datetime).notNull()
                t.column("fileSizeBytes", .integer).notNull()
                t.column("codec", .text).notNull()
                t.column("resolution", .text).notNull()
            }

            try db.create(table: EditedClip.databaseTableName) { t in
                t.column("id", .text).primaryKey()
                t.column("sourceSessionIds", .text).notNull()
                t.column("sourceChunkIds", .text).notNull()
                t.column("filePath", .text).notNull()
                t.column("clipType", .text).notNull()
                t.column("startTime", .datetime).notNull()
                t.column("endTime", .datetime).notNull()
                t.column("durationSeconds", .double).notNull()
                t.column("fileSizeBytes", .integer).notNull()
                t.column("codec", .text).notNull()
                t.column("resolution", .text).notNull()
                t.column("createdAt", .datetime).notNull()
                t.column("mergeParts", .text)
            }
        }
    }

    // MARK: - Session

    func saveSession(_ session: Session) async throws {
        try await Task.detached { [dbQueue] in
            try dbQueue.write { db in
                try session.save(db)
            }
        }.value
    }

    func fetchSession(id: String) async throws -> Session? {
        try await Task.detached { [dbQueue] in
            try dbQueue.read { db in
                try Session.fetchOne(db, key: id)
            }
        }.value
    }

    func fetchAllSessions() async throws -> [Session] {
        try await Task.detached { [dbQueue] in
            try dbQueue.read { db in
                try Session.order(Column("startTime").desc).fetchAll(db)
            }
        }.value
    }

    func deleteSession(id: String) async throws {
        try await Task.detached { [dbQueue] in
            try dbQueue.write { db in
                _ = try Session.deleteOne(db, key: id)
            }
        }.value
    }

    func fetchMostRecentSession() async throws -> Session? {
        try await Task.detached { [dbQueue] in
            try dbQueue.read { db in
                try Session
                    .filter(Column("status") == "completed")
                    .order(Column("startTime").desc)
                    .fetchOne(db)
            }
        }.value
    }

    // MARK: - LocationPoint

    func saveLocationPoint(_ point: LocationPoint) async throws {
        try await Task.detached { [dbQueue] in
            try dbQueue.write { db in
                try point.save(db)
            }
        }.value
    }

    func fetchLocationPoints(sessionId: String) async throws -> [LocationPoint] {
        try await Task.detached { [dbQueue] in
            try dbQueue.read { db in
                try LocationPoint
                    .filter(Column("sessionId") == sessionId)
                    .order(Column("timestamp").asc)
                    .fetchAll(db)
            }
        }.value
    }

    // MARK: - VideoChunk

    func saveVideoChunk(_ chunk: VideoChunk) async throws {
        try await Task.detached { [dbQueue] in
            try dbQueue.write { db in
                try chunk.save(db)
            }
        }.value
    }

    func fetchVideoChunks(sessionId: String) async throws -> [VideoChunk] {
        try await Task.detached { [dbQueue] in
            try dbQueue.read { db in
                try VideoChunk
                    .filter(Column("sessionId") == sessionId)
                    .order(Column("startTime").asc)
                    .fetchAll(db)
            }
        }.value
    }

    // MARK: - EditedClip

    func saveEditedClip(_ clip: EditedClip) async throws {
        try await Task.detached { [dbQueue] in
            try dbQueue.write { db in
                try clip.save(db)
            }
        }.value
    }

    func fetchEditedClip(id: String) async throws -> EditedClip? {
        try await Task.detached { [dbQueue] in
            try dbQueue.read { db in
                try EditedClip.fetchOne(db, key: id)
            }
        }.value
    }

    func fetchAllClips() async throws -> [EditedClip] {
        try await Task.detached { [dbQueue] in
            try dbQueue.read { db in
                try EditedClip.order(Column("createdAt").desc).fetchAll(db)
            }
        }.value
    }

    func deleteClip(id: String) async throws {
        try await Task.detached { [dbQueue] in
            try dbQueue.write { db in
                _ = try EditedClip.deleteOne(db, key: id)
            }
        }.value
    }
}
