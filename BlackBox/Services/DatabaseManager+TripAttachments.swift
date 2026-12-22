import Foundation
import GRDB

nonisolated extension DatabaseManager {
    private static var attachmentRecordKind: String { "BlackBox.tripAttachment" }

    func reserveAttachment(_ attachment: TripAttachment, directory: URL) async throws {
        try await dbQueue.write { db in
            try Self.requireMediaOwner(attachment.sessionID, in: db)
            let mode = try String.fetchOne(db, sql: "SELECT recordingMode FROM session WHERE id = ? AND status = 'active'",
                                          arguments: [attachment.sessionID])
            guard mode == TripRecordingMode.noMedia.rawValue else { throw TripMediaError.ownerUnavailable }
            try db.execute(sql: """
                INSERT INTO tripAttachment (id, sessionId, kind, state) VALUES (?, ?, ?, 'capturing')
                """, arguments: [attachment.id.uuidString, attachment.sessionID, attachment.kind.rawValue])
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
    }

    func stampAttachment(
        _ attachment: TripAttachment, at date: Date, placement: TripAttachment.Placement?
    ) async throws {
        try await dbQueue.write { [attachmentCipher] db in
            try Self.requireMediaOwner(attachment.sessionID, in: db)
            try db.execute(sql: """
                UPDATE tripAttachment SET capturedAt = ?, placement = ?
                WHERE id = ? AND sessionId = ? AND capturedAt IS NULL AND state = 'capturing'
                """, arguments: [
                    date, try Self.sealedPlacement(placement, attachment: attachment, cipher: attachmentCipher),
                    attachment.id.uuidString, attachment.sessionID
                ])
        }
    }

    func transitionAttachment(_ attachment: TripAttachment, from: TripAttachment.State, to: TripAttachment.State) async throws {
        try await dbQueue.write { db in
            try Self.requireMediaOwner(attachment.sessionID, in: db)
            try db.execute(sql: """
                UPDATE tripAttachment SET state = ? WHERE id = ? AND sessionId = ? AND state = ? AND capturedAt IS NOT NULL
                """, arguments: [to.rawValue, attachment.id.uuidString, attachment.sessionID, from.rawValue])
            if db.changesCount == 0 {
                let state = try String.fetchOne(db, sql: "SELECT state FROM tripAttachment WHERE id = ? AND sessionId = ?",
                                                arguments: [attachment.id.uuidString, attachment.sessionID])
                guard state == to.rawValue else { throw TripMediaError.staleAttempt }
            }
        }
    }

    func placeAttachment(_ attachment: TripAttachment, placement: TripAttachment.Placement) async throws {
        try await dbQueue.write { [attachmentCipher] db in
            try Self.requireMediaOwner(attachment.sessionID, in: db)
            try db.execute(sql: """
                UPDATE tripAttachment SET placement = ? WHERE id = ? AND sessionId = ? AND placement IS NULL AND state = 'saved'
                """, arguments: [
                    try Self.sealedPlacement(placement, attachment: attachment, cipher: attachmentCipher),
                    attachment.id.uuidString, attachment.sessionID
                ])
        }
    }

    func fetchAttachments(sessionID: String?) async throws -> [TripAttachment] {
        try await dbQueue.read { [attachmentCipher] db in
            let rows = try Row.fetchAll(db, sql: """
                SELECT * FROM tripAttachment WHERE (? IS NULL OR sessionId = ?)
                AND sessionId NOT IN (SELECT sessionId FROM tripDeletion) ORDER BY capturedAt, id
                """, arguments: [sessionID, sessionID])
            return try rows.map { row in
                let id: String = row["id"]
                let sessionID: String = row["sessionId"]
                guard let uuid = UUID(uuidString: id),
                      let kind = TripAttachment.Kind(rawValue: row["kind"]),
                      let state = TripAttachment.State(rawValue: row["state"])
                else { throw TripMediaError.staleAttempt }
                let payload: Data? = row["placement"]
                let placement = try payload.map {
                    let opened = try attachmentCipher.open(
                        $0, recordKind: Self.attachmentRecordKind, identity: [sessionID, id]
                    )
                    return try JSONDecoder().decode(TripAttachment.Placement.self, from: opened)
                }
                return TripAttachment(
                    id: uuid, sessionID: sessionID, kind: kind,
                    capturedAt: row["capturedAt"], state: state, placement: placement
                )
            }
        }
    }

    func discardAttachment(_ attachment: TripAttachment, file: URL) async throws {
        try await dbQueue.write { db in
            do {
                try FileManager.default.removeItem(at: file)
            } catch CocoaError.fileNoSuchFile, CocoaError.fileReadNoSuchFile {
                // A concurrently removed file already satisfies the deletion.
            }
            try db.execute(sql: "DELETE FROM tripAttachment WHERE id = ? AND sessionId = ?",
                           arguments: [attachment.id.uuidString, attachment.sessionID])
        }
    }

    private static func sealedPlacement(
        _ placement: TripAttachment.Placement?, attachment: TripAttachment, cipher: LocationPayloadCipher
    ) throws -> Data? {
        guard let placement else { return nil }
        return try cipher.seal(
            JSONEncoder().encode(placement), recordKind: attachmentRecordKind,
            identity: [attachment.sessionID, attachment.id.uuidString]
        )
    }
}
