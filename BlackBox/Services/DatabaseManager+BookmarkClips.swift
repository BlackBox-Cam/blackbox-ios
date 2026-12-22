import Foundation
import GRDB

nonisolated extension DatabaseManager {
    func reserveBookmarkClip(id: String, sessionID: String) async throws {
        try await dbQueue.write { db in
            try Self.requireMediaOwner(sessionID, in: db)
            try db.execute(sql: """
                INSERT INTO pendingBookmarkClip (id, sessionId) VALUES (?, ?)
                ON CONFLICT(id) DO NOTHING
                """, arguments: [id, sessionID])
        }
    }

    func publishBookmarkClip(_ clip: EditedClip, sessionID: String, staged: URL, final: URL) async throws {
        try await dbQueue.write { db in
            try Self.requireMediaOwner(sessionID, in: db)
            try db.execute(sql: "UPDATE pendingBookmarkClip SET metadata = ? WHERE id = ? AND sessionId = ?",
                           arguments: [try JSONEncoder().encode(clip), clip.id, sessionID])
            guard db.changesCount == 1 else { throw TripMediaError.staleAttempt }
        }

        try await dbQueue.write { db in
            if try EditedClip.fetchOne(db, key: clip.id) != nil { return }
            try Self.requireMediaOwner(sessionID, in: db)
            let files = FileManager.default
            if !files.fileExists(atPath: final.path) { try files.moveItem(at: staged, to: final) }
            try clip.insert(db)
            try db.execute(sql: "DELETE FROM pendingBookmarkClip WHERE id = ?", arguments: [clip.id])
        }
    }

    func reconcileBookmarkClip(id: String, staged: URL, final: URL) async throws {
        try await dbQueue.write { db in
            let files = FileManager.default
            if files.fileExists(atPath: staged.path) { try files.removeItem(at: staged) }
            if files.fileExists(atPath: final.path), try EditedClip.fetchOne(db, key: id) == nil {
                if let bytes = try Data.fetchOne(db, sql: "SELECT metadata FROM pendingBookmarkClip WHERE id = ?", arguments: [id]) {
                    // A final file was atomically renamed after validation and is now independent of its source trip.
                    try JSONDecoder().decode(EditedClip.self, from: bytes).insert(db)
                } else {
                    try files.removeItem(at: final)
                }
            }
            try db.execute(sql: "DELETE FROM pendingBookmarkClip WHERE id = ?", arguments: [id])
        }
    }

    func pendingBookmarkClipIDs() async throws -> [String] {
        try await dbQueue.read { db in try String.fetchAll(db, sql: "SELECT id FROM pendingBookmarkClip") }
    }

    func autoDeleteClip(id: String, file: URL, thumbnail: URL) async throws {
        try await dbQueue.write { db in
            guard let clip = try EditedClip.fetchOne(db, key: id), clip.isProtected != true else { return }
            let files = FileManager.default
            for url in [file, thumbnail] {
                do { try files.removeItem(at: url) }
                catch CocoaError.fileNoSuchFile, CocoaError.fileReadNoSuchFile { continue }
            }
            _ = try EditedClip.deleteOne(db, key: id)
        }
    }
}
