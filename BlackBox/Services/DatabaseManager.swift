import Foundation
import GRDB

nonisolated final class DatabaseManager: DatabaseManagerProtocol, Sendable {
    let dbQueue: DatabaseQueue
    private let locationCheckpoints: EncryptedLocationCheckpoints
    private let tripTraces: EncryptedTripTraces
    let plannedTrips: EncryptedPlannedTrips
    let locationCipher: LocationPayloadCipher

    @concurrent
    static func openForLaunch() async throws -> DatabaseManager {
        try Task.checkCancellation()
        return try DatabaseManager()
    }

    convenience init() throws {
        let appSupport = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        try self.init(
            databaseURL: appSupport.appending(path: "blackbox.sqlite"),
            locationKeyStore: LocationEncryptionKeyStore(service: Bundle.main.bundleIdentifier ?? "blackbox")
        )
    }

    init(databaseURL: URL, locationKeyStore: LocationEncryptionKeyStore) throws {
        var configuration = Configuration()
        // Acquire the write reservation before reading transition state in a write transaction.
        configuration.defaultTransactionKind = .immediate
        configuration.busyMode = .timeout(2)
        let queue = try DatabaseQueue(path: databaseURL.path(percentEncoded: false), configuration: configuration)
        try FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
            ofItemAtPath: databaseURL.path(percentEncoded: false)
        )
        try Self.createTables(in: queue)
        locationCheckpoints = try EncryptedLocationCheckpoints(queue: queue, keyStore: locationKeyStore)
        let key = try locationKeyStore.loadExistingKey()
        tripTraces = EncryptedTripTraces(key: key)
        plannedTrips = EncryptedPlannedTrips(key: key)
        locationCipher = LocationPayloadCipher(key: key)
        dbQueue = queue
        try addMissingColumns()
    }

    /// Columns added after the first release, for databases created before them.
    private func addMissingColumns() throws {
        try dbQueue.write { db in
            let sessionColumns = Set(try db.columns(in: Session.databaseTableName).map(\.name))
            try db.alter(table: Session.databaseTableName) { table in
                if !sessionColumns.contains("recordingMode") {
                    table.add(column: "recordingMode", .text).notNull().defaults(to: TripRecordingMode.video.rawValue)
                }
                if !sessionColumns.contains("startReason") {
                    table.add(column: "startReason", .text)
                }
                if !sessionColumns.contains("stopReason") {
                    table.add(column: "stopReason", .text)
                }
                if !sessionColumns.contains("activeDurationSeconds") {
                    table.add(column: "activeDurationSeconds", .double)
                }
                if !sessionColumns.contains("lastRecordedAt") {
                    table.add(column: "lastRecordedAt", .datetime)
                }
                if !sessionColumns.contains("videoLocationEnabled") {
                    table.add(column: "videoLocationEnabled", .boolean)
                }
                if !sessionColumns.contains("videoOverlayIncomplete") {
                    table.add(column: "videoOverlayIncomplete", .boolean)
                }
                if !sessionColumns.contains("traceIncomplete") {
                    table.add(column: "traceIncomplete", .boolean)
                }
                if !sessionColumns.contains("usesDualCamera") {
                    table.add(column: "usesDualCamera", .boolean)
                }
                if !sessionColumns.contains("distanceCoverage") {
                    table.add(column: "distanceCoverage", .text)
                }
            }

            let chunkColumns = Set(try db.columns(in: VideoChunk.databaseTableName).map(\.name))
            try db.alter(table: VideoChunk.databaseTableName) { table in
                if !chunkColumns.contains("storedRole") {
                    table.add(column: "storedRole", .text)
                }
                if !chunkColumns.contains("playableDuration") {
                    table.add(column: "playableDuration", .double)
                }
            }

            try db.execute(sql: """
                CREATE TABLE IF NOT EXISTS tripVideoOutput (
                    sessionId TEXT NOT NULL REFERENCES session(id) ON DELETE CASCADE,
                    role TEXT NOT NULL,
                    attemptID TEXT NOT NULL,
                    state TEXT NOT NULL CHECK (state IN ('pending', 'ready', 'interrupted')),
                    recordedSpans TEXT,
                    PRIMARY KEY (sessionId, role)
                );
                CREATE TABLE IF NOT EXISTS tripDeletion (
                    sessionId TEXT PRIMARY KEY NOT NULL REFERENCES session(id) ON DELETE CASCADE
                );
                CREATE TABLE IF NOT EXISTS tripAttachment (
                    id TEXT PRIMARY KEY NOT NULL,
                    sessionId TEXT NOT NULL REFERENCES session(id) ON DELETE CASCADE,
                    kind TEXT NOT NULL CHECK (kind IN ('photo', 'video')),
                    state TEXT NOT NULL CHECK (state IN ('capturing', 'draft', 'saved')),
                    capturedAt DATETIME,
                    placement BLOB
                );
                CREATE INDEX IF NOT EXISTS tripAttachment_sessionId ON tripAttachment(sessionId);
                CREATE TABLE IF NOT EXISTS tripBookmark (
                    id TEXT PRIMARY KEY NOT NULL,
                    sessionId TEXT NOT NULL REFERENCES session(id) ON DELETE CASCADE,
                    timestamp DATETIME NOT NULL,
                    origin TEXT NOT NULL,
                    position BLOB
                );
                CREATE INDEX IF NOT EXISTS tripBookmark_sessionId ON tripBookmark(sessionId, timestamp);
                CREATE TABLE IF NOT EXISTS tripSchedule (
                    confirmationOrder INTEGER PRIMARY KEY AUTOINCREMENT,
                    id TEXT UNIQUE NOT NULL,
                    revision INTEGER NOT NULL,
                    confirmedAt DATETIME NOT NULL,
                    scheduledAt DATETIME NOT NULL,
                    timeZoneId TEXT NOT NULL,
                    status TEXT NOT NULL,
                    actualStart DATETIME,
                    observedOutside BOOLEAN NOT NULL DEFAULT 0,
                    sessionId TEXT REFERENCES session(id) ON DELETE SET NULL,
                    payload BLOB NOT NULL
                );
                CREATE TABLE IF NOT EXISTS tripScheduleEvent (
                    sessionId TEXT NOT NULL REFERENCES session(id) ON DELETE CASCADE,
                    kind TEXT NOT NULL,
                    submitted BOOLEAN NOT NULL DEFAULT 0,
                    PRIMARY KEY (sessionId, kind)
                );
                CREATE TABLE IF NOT EXISTS tripTemplate (
                    id TEXT PRIMARY KEY NOT NULL,
                    payload BLOB NOT NULL
                );
                CREATE TABLE IF NOT EXISTS tripIncidentSuggestion (
                    id TEXT PRIMARY KEY NOT NULL,
                    sessionId TEXT NOT NULL REFERENCES session(id) ON DELETE CASCADE,
                    timestamp DATETIME NOT NULL,
                    kind TEXT NOT NULL,
                    state TEXT NOT NULL,
                    position BLOB
                );
                CREATE INDEX IF NOT EXISTS tripIncidentSuggestion_sessionId ON tripIncidentSuggestion(sessionId);
                CREATE TABLE IF NOT EXISTS tripStopVisit (
                    sessionId TEXT NOT NULL REFERENCES session(id) ON DELETE CASCADE,
                    stopId TEXT NOT NULL,
                    payload BLOB NOT NULL,
                    PRIMARY KEY (sessionId, stopId)
                );
                CREATE TABLE IF NOT EXISTS tripAddedStop (
                    sessionId TEXT NOT NULL REFERENCES session(id) ON DELETE CASCADE,
                    stopId TEXT NOT NULL,
                    payload BLOB NOT NULL,
                    PRIMARY KEY (sessionId, stopId)
                );
                CREATE TABLE IF NOT EXISTS pendingBookmarkClip (
                    id TEXT PRIMARY KEY NOT NULL,
                    sessionId TEXT NOT NULL,
                    metadata BLOB
                );

                """)

            if try !db.columns(in: "tripVideoOutput").contains(where: { $0.name == "recordedSpans" }) {
                try db.alter(table: "tripVideoOutput") { $0.add(column: "recordedSpans", .text) }
            }

            let clipColumns = try db.columns(in: EditedClip.databaseTableName).map(\.name)
            if !clipColumns.contains("isProtected") || !clipColumns.contains("sourceRole") {
                try db.alter(table: EditedClip.databaseTableName) { table in
                    if !clipColumns.contains("isProtected") { table.add(column: "isProtected", .boolean) }
                    if !clipColumns.contains("sourceRole") { table.add(column: "sourceRole", .text) }
                }
            }
            if !clipColumns.contains("mergeParts") {
                try db.alter(table: EditedClip.databaseTableName) { t in
                    t.add(column: "mergeParts", .text)
                }
            }
        }
    }

    private static func createTables(in queue: DatabaseQueue) throws {
        try queue.write { db in
            try db.create(table: Session.databaseTableName, options: .ifNotExists) { t in
                t.column("id", .text).primaryKey()
                t.column("startTime", .datetime).notNull()
                t.column("endTime", .datetime)
                t.column("status", .text).notNull().defaults(to: "active")
                t.column("totalDistanceMetres", .double).notNull().defaults(to: 0)
                t.column("averageSpeedKmh", .double).notNull().defaults(to: 0)
                t.column("topSpeedKmh", .double).notNull().defaults(to: 0)
                t.column("totalFileSizeBytes", .integer).notNull().defaults(to: 0)
            }

            try db.execute(sql: """
                CREATE TABLE IF NOT EXISTS plannedTrip (
                    id TEXT PRIMARY KEY NOT NULL,
                    sessionId TEXT UNIQUE REFERENCES session(id) ON DELETE CASCADE,
                    payload BLOB NOT NULL
                );
                CREATE UNIQUE INDEX IF NOT EXISTS plannedTrip_oneArmed ON plannedTrip ((1))
                    WHERE sessionId IS NULL;
                """)

            try db.create(table: "tripTraceBatch", options: .ifNotExists) { t in
                t.column("sessionId", .text).notNull().references(Session.databaseTableName, onDelete: .cascade)
                t.column("sequence", .integer).notNull()
                t.column("payload", .blob).notNull()
                t.primaryKey(["sessionId", "sequence"])
            }

            try db.create(table: VideoChunk.databaseTableName, options: .ifNotExists) { t in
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

            try db.create(table: EditedClip.databaseTableName, options: .ifNotExists) { t in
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
        try await Task.detached { [dbQueue, locationCipher] in
            try dbQueue.write { db in
                try session.save(db)
                if session.status == "completed", let end = session.endTime {
                    try Self.closeStopVisits(sessionID: session.id, at: end, using: locationCipher, in: db)
                }
                if session.status == "completed", session.stopReason == .arrival {
                    try db.execute(sql: """
                        INSERT OR IGNORE INTO tripScheduleEvent (sessionId, kind)
                        SELECT sessionId, 'end' FROM tripSchedule WHERE sessionId = ? AND status = 'started'
                        """, arguments: [session.id])
                }
            }
        }.value
    }

    func fetchSession(id: String) async throws -> Session? {
        try await Task.detached { [dbQueue] in
            try dbQueue.read { db in
                try Session.filter(Column("id") == id)
                    .filter(sql: "id NOT IN (SELECT sessionId FROM tripDeletion)").fetchOne(db)
            }
        }.value
    }

    func fetchAllSessions() async throws -> [Session] {
        try await Task.detached { [dbQueue] in
            try dbQueue.read { db in
                try Session.filter(sql: "id NOT IN (SELECT sessionId FROM tripDeletion)")
                    .order(Column("startTime").desc).fetchAll(db)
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
                    .filter(sql: "id NOT IN (SELECT sessionId FROM tripDeletion)")
                    .order(Column("startTime").desc)
                    .fetchOne(db)
            }
        }.value
    }

    // MARK: - Planned trips

    func fetchTripTemplates() async throws -> [TripTemplate] {
        try await dbQueue.read { [plannedTrips] db in try plannedTrips.templates(in: db) }
    }

    func saveTripTemplate(_ template: TripTemplate, replacing: Bool) async throws -> Bool {
        try await dbQueue.write { [plannedTrips] db in
            try plannedTrips.saveTemplate(template, replacing: replacing, in: db)
        }
    }

    func deleteTripTemplate(id: String) async throws {
        try await dbQueue.write { db in
            try db.execute(sql: "DELETE FROM tripTemplate WHERE id = ?", arguments: [id])
        }
    }

    func armPlan(_ plan: PlannedTrip) async throws {
        try await Task.detached { [dbQueue, plannedTrips] in
            try dbQueue.write { try plannedTrips.arm(plan, in: $0) }
        }.value
    }

    func replaceArmedPlan(id: String, with plan: PlannedTrip) async throws -> Bool {
        try await Task.detached { [dbQueue, plannedTrips] in
            try dbQueue.write { db in
                guard try plannedTrips.cancel(id: id, in: db) else { return false }
                try plannedTrips.arm(plan, in: db)
                return true
            }
        }.value
    }

    func fetchArmedPlan() async throws -> PlannedTrip? {
        try await Task.detached { [dbQueue, plannedTrips] in
            try dbQueue.read { try plannedTrips.armed(in: $0) }
        }.value
    }

    func fetchPlan(sessionID: String) async throws -> PlannedTrip? {
        try await Task.detached { [dbQueue, plannedTrips] in
            try dbQueue.read { try plannedTrips.plan(sessionID: sessionID, in: $0) }
        }.value
    }

    func cancelPlan(id: String) async throws -> Bool {
        try await Task.detached { [dbQueue, plannedTrips] in
            try dbQueue.write { try plannedTrips.cancel(id: id, in: $0) }
        }.value
    }

    func claimPlan(id: String, session: Session) async throws -> Bool {
        try await Task.detached { [dbQueue, plannedTrips] in
            try dbQueue.write { db in
                if try plannedTrips.claim(id: id, session: session, in: db) { return true }
                return try Self.claimScheduledPlan(id: id, session: session, using: plannedTrips, in: db)
            }
        }.value
    }

    func discardUnstartedSession(id: String) async throws {
        try await Task.detached { [dbQueue, plannedTrips] in
            try dbQueue.write { db in
                let schedule = try String.fetchOne(db, sql: "SELECT id FROM tripSchedule WHERE sessionId = ?", arguments: [id])
                if schedule != nil {
                    _ = try Session.deleteOne(db, key: id)
                } else {
                    try plannedTrips.discardUnstarted(sessionID: id, in: db)
                }
            }
        }.value
    }

    // MARK: - LocationPoint

    func saveLocationPoint(_ point: LocationPoint) async throws {
        try await Task.detached { [dbQueue, locationCheckpoints] in
            try dbQueue.write { db in
                try locationCheckpoints.save(point, in: db)
            }
        }.value
    }

    func fetchLocationPoints(sessionId: String) async throws -> [LocationPoint] {
        try await Task.detached { [dbQueue, locationCheckpoints] in
            try dbQueue.read { db in
                try locationCheckpoints.fetch(sessionId: sessionId, in: db)
            }
        }.value
    }

    // MARK: - Trip trace

    func saveTraceBatch(_ batch: TripTraceBatch) async throws {
        try await Task.detached { [dbQueue, tripTraces] in
            try dbQueue.write { db in
                try tripTraces.save(batch, in: db)
            }
        }.value
    }

    func fetchTraceBatches(sessionID: String) async throws -> [TripTraceBatch] {
        try await Task.detached { [dbQueue, tripTraces] in
            try dbQueue.read { db in
                try tripTraces.fetch(sessionID: sessionID, in: db)
            }
        }.value
    }

    func fetchTraceDistance(sessionID: String) async throws -> TripDistanceAccumulator {
        try await Task.detached { [dbQueue, tripTraces] in
            try dbQueue.read { db in
                try tripTraces.distance(sessionID: sessionID, in: db)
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
        try await fetchVideoChunks(sessionId: sessionId, role: .single)
    }

    func fetchVideoChunks(sessionId: String, role: TripVideoRole?) async throws -> [VideoChunk] {
        try await dbQueue.read { db in
            var request = VideoChunk.filter(Column("sessionId") == sessionId)
            if let role {
                request = request.filter(sql: "COALESCE(storedRole, 'single') = ?", arguments: [role.rawValue])
            }
            return try request.order(Column("startTime"), Column("id")).fetchAll(db)
        }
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
