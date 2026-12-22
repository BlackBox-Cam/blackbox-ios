import Foundation
import GRDB

nonisolated extension DatabaseManager {
    enum TripMediaError: Error {
        case ownerUnavailable
        case staleAttempt
    }

    func beginTripDeletion(id: String) async throws {
        try await dbQueue.write { db in
            try db.execute(sql: """
                INSERT OR IGNORE INTO tripDeletion (sessionId)
                SELECT id FROM session WHERE id = ?
                """, arguments: [id])
        }
    }

    func pendingTripDeletions() async throws -> [String] {
        try await dbQueue.read { db in
            try String.fetchAll(db, sql: "SELECT sessionId FROM tripDeletion")
        }
    }

    func writeTripThumbnail(_ data: Data, sessionID: String, to url: URL) async throws {
        try await dbQueue.write { db in
            try Self.requireMediaOwner(sessionID, in: db)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
        }
    }

    func fetchTripVideoOutputs(sessionID: String) async throws -> [TripVideoOutput] {
        try await dbQueue.read { db in
            try TripVideoOutput.fetchAll(db, sql: """
                SELECT * FROM tripVideoOutput WHERE sessionId = ?
                  AND sessionId NOT IN (SELECT sessionId FROM tripDeletion)
                ORDER BY role
                """, arguments: [sessionID])
        }
    }

    func reserveTripVideoOutput(
        sessionID: String, role: TripVideoRole, sessionsDirectory: URL
    ) async throws -> TripVideoOutput? {
        try await dbQueue.write { db in
            try Self.requireMediaOwner(sessionID, in: db)
            if let existing = try Self.output(sessionID: sessionID, role: role, in: db) {
                let final = existing.finalURL(in: existing.directory(in: sessionsDirectory))
                if existing.state == .pending ||
                    (existing.state == .ready && FileManager.default.fileExists(atPath: final.path)) {
                    return nil
                }
            }

            let attempt = TripVideoOutput(sessionId: sessionID, role: role, attemptID: UUID(), state: .pending)
            try FileManager.default.createDirectory(at: attempt.directory(in: sessionsDirectory), withIntermediateDirectories: true)
            try attempt.save(db)
            return attempt
        }
    }

    func prepareTripVideoOutput(_ attempt: TripVideoOutput, spans: [TripVideoOutput.RecordedSpan]) async throws {
        try await dbQueue.write { db in
            try Self.requireMediaOwner(attempt.sessionId, in: db)
            var output = try Self.requireAttempt(attempt, in: db)
            guard output.state == .pending else { return }
            output.recordedSpans = spans
            try output.update(db)
        }
    }

    /// The caller validates staged media before publication. The rename and catalog update run
    /// under the same write reservation as deletion. Recovery handles a crash after the rename.
    func publishTripVideoOutput(_ attempt: TripVideoOutput, sessionsDirectory: URL) async throws {
        try await dbQueue.write { db in
            try Self.requireMediaOwner(attempt.sessionId, in: db)
            var output = try Self.requireAttempt(attempt, in: db)
            guard output.state == .pending else { return }
            let directory = output.directory(in: sessionsDirectory)
            let final = output.finalURL(in: directory)
            let files = FileManager.default
            if !files.fileExists(atPath: final.path) {
                try files.moveItem(at: output.stagingURL(in: directory), to: final)
            }
            output.state = .ready
            try output.update(db)
        }
    }

    func interruptTripVideoOutput(_ attempt: TripVideoOutput, sessionsDirectory: URL) async throws {
        try await dbQueue.write { db in
            try Self.requireMediaOwner(attempt.sessionId, in: db)
            var output = try Self.requireAttempt(attempt, in: db)
            guard output.state == .pending else { return }
            try Self.reconcile(&output, sessionsDirectory: sessionsDirectory, in: db)
        }
    }

    func recoverTripVideoOutputs(sessionsDirectory: URL) async throws {
        try await dbQueue.write { db in
            let outputs = try TripVideoOutput.fetchAll(db, sql: """
                SELECT tripVideoOutput.* FROM tripVideoOutput
                LEFT JOIN tripDeletion USING (sessionId)
                WHERE tripDeletion.sessionId IS NULL
                """)
            for var output in outputs {
                try Self.reconcile(&output, sessionsDirectory: sessionsDirectory, in: db)
            }
        }
    }

    private static func reconcile(
        _ output: inout TripVideoOutput, sessionsDirectory: URL, in db: Database
    ) throws {
        let directory = output.directory(in: sessionsDirectory)
        let staged = output.stagingURL(in: directory)
        let files = FileManager.default
        let state: TripVideoOutput.State = files.fileExists(atPath: output.finalURL(in: directory).path)
            ? .ready : .interrupted
        if files.fileExists(atPath: staged.path) {
            try files.removeItem(at: staged)
        }
        if output.state != state {
            output.state = state
            try output.update(db)
        }
    }

    private static func output(sessionID: String, role: TripVideoRole, in db: Database) throws -> TripVideoOutput? {
        try TripVideoOutput.fetchOne(
            db, sql: "SELECT * FROM tripVideoOutput WHERE sessionId = ? AND role = ?",
            arguments: [sessionID, role.rawValue]
        )
    }

    private static func requireAttempt(_ attempt: TripVideoOutput, in db: Database) throws -> TripVideoOutput {
        guard let output = try output(sessionID: attempt.sessionId, role: attempt.role, in: db),
              output.attemptID == attempt.attemptID, output.state != .interrupted
        else { throw TripMediaError.staleAttempt }
        return output
    }

    private static func requireMediaOwner(_ id: String, in db: Database) throws {
        let owner = try String.fetchOne(db, sql: """
            SELECT id FROM session WHERE id = ? AND id NOT IN (SELECT sessionId FROM tripDeletion)
            """, arguments: [id])
        guard owner != nil else { throw TripMediaError.ownerUnavailable }
    }
}
