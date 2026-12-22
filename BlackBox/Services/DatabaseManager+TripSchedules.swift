import Foundation
import GRDB

nonisolated extension DatabaseManager {
    func fetchTripSchedules() async throws -> [TripSchedule] {
        try await dbQueue.read { [plannedTrips] db in
            try Row.fetchAll(db, sql: "SELECT * FROM tripSchedule ORDER BY scheduledAt, confirmationOrder")
                .map { try Self.decodeSchedule($0, using: plannedTrips) }
        }
    }

    func confirmTripSchedule(
        plan: PlannedTrip, at date: Date, timeZone: TimeZone, replacing: TripSchedule?
    ) async throws -> TripSchedule? {
        try await dbQueue.write { [plannedTrips] db in
            let confirmedAt = Date.now
            guard date > confirmedAt else { return nil }
            let id = replacing?.id ?? UUID().uuidString
            let revision = (replacing?.revision ?? 0) + 1
            let bytes = try plannedTrips.sealSchedulePlan(plan, id: id, revision: revision)
            if let replacing {
                try db.execute(sql: """
                    UPDATE tripSchedule
                    SET revision = ?, confirmedAt = ?, scheduledAt = ?, timeZoneId = ?, status = 'scheduled', observedOutside = 0, payload = ?
                    WHERE id = ? AND revision = ? AND sessionId IS NULL AND status IN ('scheduled', 'waitingForArrival', 'conflict')
                    """, arguments: [revision, confirmedAt, date, timeZone.identifier, bytes, id, replacing.revision])
                guard db.changesCount == 1 else { return nil }
            } else {
                try db.execute(sql: """
                    INSERT INTO tripSchedule (id, revision, confirmedAt, scheduledAt, timeZoneId, status, payload)
                    VALUES (?, ?, ?, ?, ?, 'scheduled', ?)
                    """, arguments: [id, revision, confirmedAt, date, timeZone.identifier, bytes])
            }
            return try Row.fetchOne(db, sql: "SELECT * FROM tripSchedule WHERE id = ?", arguments: [id])
                .map { try Self.decodeSchedule($0, using: plannedTrips) }
        }
    }

    func cancelTripSchedule(_ schedule: TripSchedule) async throws -> Bool {
        try await dbQueue.write { db in
            try db.execute(sql: """
                DELETE FROM tripSchedule WHERE id = ? AND revision = ?
                AND sessionId IS NULL AND status IN ('scheduled', 'waitingForArrival', 'conflict')
                """, arguments: [schedule.id, schedule.revision])
            return db.changesCount == 1
        }
    }

    static func claimScheduledPlan(id: String, session: Session, using store: EncryptedPlannedTrips, in db: Database) throws -> Bool {
        guard let row = try Row.fetchOne(db, sql: """
            SELECT * FROM tripSchedule WHERE id || '.' || revision = ? AND sessionId IS NULL
            AND status IN ('scheduled', 'waitingForArrival', 'conflict')
            """, arguments: [id]) else { return false }
        let schedule = try decodeSchedule(row, using: store)
        guard schedule.status != .conflict || session.startReason == .manual else { return false }
        try store.insertClaimedSchedulePlan(schedule.plan, session: session, in: db)
        try db.execute(sql: "UPDATE tripSchedule SET sessionId = ? WHERE id = ?", arguments: [session.id, schedule.id])
        return true
    }

    func recoverScheduleClaims() async throws {
        try await dbQueue.write { db in
            // Crash recovery has already ended any recording with evidence of captured data.
            try db.execute(sql: """
                UPDATE tripSchedule SET status = 'started', actualStart = (
                    SELECT startTime FROM session WHERE id = tripSchedule.sessionId
                )
                WHERE status != 'started' AND sessionId IN (
                    SELECT id FROM session WHERE endTime > startTime
                )
                """)
            try db.execute(sql: """
                DELETE FROM session WHERE id IN (
                    SELECT sessionId FROM tripSchedule WHERE status != 'started' AND sessionId IS NOT NULL
                ) AND endTime = startTime
                """)
        }
    }

    func activateTripSchedule(sessionID: String, at date: Date) async throws -> String? {
        try await dbQueue.write { db in
            let scheduleID = try String.fetchOne(db, sql: """
                UPDATE tripSchedule SET status = 'started', actualStart = ?
                WHERE sessionId = ? AND status != 'started' RETURNING id
                """, arguments: [date, sessionID])
            if scheduleID != nil {
                try db.execute(sql: """
                    INSERT OR IGNORE INTO tripScheduleEvent (sessionId, kind)
                    SELECT id, 'start' FROM session WHERE id = ? AND startReason = ?
                    """, arguments: [sessionID, TripStartReason.automatic.rawValue])
            }
            return scheduleID
        }
    }

    func pendingScheduleEvents() async throws -> [TripScheduleEvent] {
        try await dbQueue.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM tripScheduleEvent WHERE submitted = 0 ORDER BY rowid")
                .compactMap { row in
                    guard let kind = TripScheduleEvent.Kind(rawValue: row["kind"]) else { return nil }
                    return TripScheduleEvent(sessionID: row["sessionId"], kind: kind)
                }
        }
    }

    func acknowledgeScheduleEvent(_ event: TripScheduleEvent) async throws {
        try await dbQueue.write { db in
            try db.execute(sql: "UPDATE tripScheduleEvent SET submitted = 1 WHERE sessionId = ? AND kind = ?",
                           arguments: [event.sessionID, event.kind.rawValue])
        }
    }

    func markTripScheduleMissed(_ schedule: TripSchedule, conflict: Bool) async throws -> Bool {
        try await dbQueue.write { db in
            let status = conflict ? TripSchedule.Status.conflict : .waitingForArrival
            try db.execute(sql: """
                UPDATE tripSchedule SET status = ? WHERE id = ? AND revision = ?
                AND sessionId IS NULL AND status = 'scheduled'
                """, arguments: [status.rawValue, schedule.id, schedule.revision])
            return db.changesCount == 1
        }
    }

    func recordScheduleOutside(_ outside: Bool, for schedule: TripSchedule) async throws {
        try await dbQueue.write { db in
            try db.execute(sql: """
                UPDATE tripSchedule SET observedOutside = ? WHERE id = ? AND revision = ?
                AND sessionId IS NULL AND status = 'scheduled'
                """, arguments: [outside, schedule.id, schedule.revision])
        }
    }

    func tripWasActive(at date: Date) async throws -> Bool {
        try await dbQueue.read { db in
            try Bool.fetchOne(db, sql: """
                SELECT EXISTS (SELECT 1 FROM session WHERE startTime <= ? AND (endTime IS NULL OR endTime > ?))
                """, arguments: [date, date]) ?? false
        }
    }

    private static func decodeSchedule(_ row: Row, using store: EncryptedPlannedTrips) throws -> TripSchedule {
        let id: String = row["id"]
        let revision: Int = row["revision"]
        guard let status = TripSchedule.Status(rawValue: row["status"]) else {
            throw EncryptedPlannedTrips.PlanError.invalidEndpoints
        }
        return TripSchedule(
            id: id, revision: revision, confirmationOrder: row["confirmationOrder"],
            confirmedAt: row["confirmedAt"], scheduledAt: row["scheduledAt"], timeZoneID: row["timeZoneId"],
            plan: try store.openSchedulePlan(row["payload"], id: id, revision: revision),
            status: (row["sessionId"] as String?) != nil && status != .started ? .starting : status, actualStart: row["actualStart"], observedOutside: row["observedOutside"]
        )
    }
}
