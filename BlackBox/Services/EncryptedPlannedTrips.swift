import CryptoKit
import Foundation
import GRDB

nonisolated struct EncryptedPlannedTrips: Sendable {
    enum PlanError: Error {
        case invalidEndpoints
        case alreadyArmed
        case incompatibleMode
    }

    private struct Payload: Codable {
        let name: String?
        let start: PlannedTrip.Endpoint
        let end: PlannedTrip.Endpoint
        let requestedMode: TripRecordingMode
        let route: PlannedRoute?
        let automatic: Bool?
        let stops: [PlannedTrip.Stop]?
        let usesDualCamera: Bool?
    }

    private static let recordKind = "BlackBox.plannedTrip"
    private let cipher: LocationPayloadCipher

    init(key: SymmetricKey) {
        cipher = LocationPayloadCipher(key: key)
    }

    func arm(_ plan: PlannedTrip, in db: Database) throws {
        try validate(plan)
        guard try armed(in: db) == nil else { throw PlanError.alreadyArmed }

        try db.execute(
            sql: "INSERT INTO plannedTrip (id, sessionId, payload) VALUES (?, NULL, ?)",
            arguments: [plan.id, try seal(plan, sessionID: nil)]
        )
    }

    func armed(in db: Database) throws -> PlannedTrip? {
        try Row.fetchOne(db, sql: "SELECT id, sessionId, payload FROM plannedTrip WHERE sessionId IS NULL")
            .map(open)
    }

    func plan(sessionID: String, in db: Database) throws -> PlannedTrip? {
        try Row.fetchOne(
            db, sql: "SELECT id, sessionId, payload FROM plannedTrip WHERE sessionId = ?",
            arguments: [sessionID]
        ).map(open)
    }

    func cancel(id: String, in db: Database) throws -> Bool {
        try db.execute(sql: "DELETE FROM plannedTrip WHERE id = ? AND sessionId IS NULL", arguments: [id])
        return db.changesCount == 1
    }

    func claim(id: String, session: Session, in db: Database) throws -> Bool {
        guard let plan = try armed(in: db), plan.id == id else { return false }
        guard session.recordingMode == plan.requestedMode ||
            (session.startReason == .automatic && session.recordingMode == .noMedia) else {
            throw PlanError.incompatibleMode
        }
        try session.insert(db)
        try db.execute(
            sql: "UPDATE plannedTrip SET sessionId = ?, payload = ? WHERE id = ? AND sessionId IS NULL",
            arguments: [session.id, try seal(plan, sessionID: session.id), id]
        )
        return true
    }

    func insertClaimedSchedulePlan(_ plan: PlannedTrip, session: Session, in db: Database) throws {
        guard session.recordingMode == plan.requestedMode ||
            (session.startReason == .automatic && session.recordingMode == .noMedia) else {
            throw PlanError.incompatibleMode
        }
        try session.insert(db)
        try db.execute(
            sql: "INSERT INTO plannedTrip (id, sessionId, payload) VALUES (?, ?, ?)",
            arguments: [plan.id, session.id, try seal(plan, sessionID: session.id)]
        )
    }

    func discardUnstarted(sessionID: String, in db: Database) throws {
        if let plan = try plan(sessionID: sessionID, in: db), try armed(in: db) == nil {
            try db.execute(
                sql: "UPDATE plannedTrip SET sessionId = NULL, payload = ? WHERE id = ?",
                arguments: [try seal(plan, sessionID: nil), plan.id]
            )
        }
        _ = try Session.deleteOne(db, key: sessionID)
    }

    func saveTemplate(_ template: TripTemplate, replacing: Bool, in db: Database) throws -> Bool {
        try validate(template.plan)
        let bytes = try encode(template.plan, name: template.name)
        let payload = try cipher.seal(bytes, recordKind: "BlackBox.tripTemplate", identity: [template.id])
        if replacing {
            try db.execute(sql: "UPDATE tripTemplate SET payload = ? WHERE id = ?", arguments: [payload, template.id])
        } else {
            try db.execute(sql: "INSERT INTO tripTemplate (id, payload) VALUES (?, ?)", arguments: [template.id, payload])
        }
        return db.changesCount == 1
    }

    func templates(in db: Database) throws -> [TripTemplate] {
        try Row.fetchAll(db, sql: "SELECT id, payload FROM tripTemplate").map { row in
            let id: String = row["id"]
            let bytes = try cipher.open(row["payload"], recordKind: "BlackBox.tripTemplate", identity: [id])
            let payload = try JSONDecoder().decode(Payload.self, from: bytes)
            guard let name = payload.name else { throw PlanError.invalidEndpoints }
            return TripTemplate(id: id, name: name, plan: plan(id: id, payload: payload))
        }
    }

    func sealSchedulePlan(_ plan: PlannedTrip, id: String, revision: Int) throws -> Data {
        try validate(plan)
        return try cipher.seal(
            encode(plan), recordKind: "BlackBox.tripSchedule", identity: [id, String(revision)]
        )
    }

    func openSchedulePlan(_ bytes: Data, id: String, revision: Int) throws -> PlannedTrip {
        let plaintext = try cipher.open(
            bytes, recordKind: "BlackBox.tripSchedule", identity: [id, String(revision)]
        )
        return plan(id: "\(id).\(revision)", payload: try JSONDecoder().decode(Payload.self, from: plaintext))
    }

    private func validate(_ plan: PlannedTrip) throws {
        guard plan.start.isValid, plan.end.isValid,
              plan.stops.count <= PlannedTrip.maximumStops,
              Set(plan.stops.map(\.id)).count == plan.stops.count,
              plan.stops.allSatisfy({ $0.endpoint.isValid })
        else { throw PlanError.invalidEndpoints }
    }

    private func encode(_ plan: PlannedTrip, name: String? = nil) throws -> Data {
        try JSONEncoder().encode(Payload(
            name: name, start: plan.start, end: plan.end, requestedMode: plan.requestedMode, route: plan.route,
            automatic: plan.automatic, stops: plan.stops.isEmpty ? nil : plan.stops, usesDualCamera: plan.usesDualCamera
        ))
    }

    private func seal(_ plan: PlannedTrip, sessionID: String?) throws -> Data {
        try cipher.seal(encode(plan), recordKind: Self.recordKind, identity: identity(id: plan.id, sessionID: sessionID))
    }

    private func open(_ row: Row) throws -> PlannedTrip {
        let id: String = row["id"]
        let sessionID: String? = row["sessionId"]
        let plaintext = try cipher.open(
            row["payload"], recordKind: Self.recordKind, identity: identity(id: id, sessionID: sessionID)
        )
        return plan(id: id, payload: try JSONDecoder().decode(Payload.self, from: plaintext))
    }

    private func plan(id: String, payload: Payload) -> PlannedTrip {
        PlannedTrip(
            id: id, start: payload.start, end: payload.end, requestedMode: payload.requestedMode,
            route: payload.route, automatic: payload.automatic, stops: payload.stops ?? [], usesDualCamera: payload.usesDualCamera
        )
    }

    private func identity(id: String, sessionID: String?) -> [String] {
        if let sessionID { return [id, "claimed", sessionID] }
        return [id, "armed"]
    }
}
