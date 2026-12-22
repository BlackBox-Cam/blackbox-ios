import Foundation
import GRDB
import Security
import Testing
import UIKit
@testable import BlackBox

@MainActor
struct TripAttachmentTests {
    @Test func choosesOnlyReliableFixesAtOrBeforeCapture() {
        let date = Date(timeIntervalSinceReferenceDate: 780_000_000)
        let fixes = [
            fix(at: date.addingTimeInterval(-15), accuracy: 2),
            fix(at: date.addingTimeInterval(-4), accuracy: 8),
            fix(at: date.addingTimeInterval(-2), accuracy: 100),
            fix(at: date.addingTimeInterval(1), accuracy: 2)
        ]
        let placement = TripAttachmentStore.capturePlacement(at: date, fixes: fixes)
        #expect(placement?.origin == .capture)
        #expect(placement?.fixTime == date.addingTimeInterval(-4))
        #expect(TripAttachmentStore.capturePlacement(at: date, fixes: [fixes[0], fixes[2], fixes[3]]) == nil)
    }

    @Test func restoresOneDraftAndPreservesPlacementAndOwner() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let service = "blackbox-attachment-tests.\(UUID())"
        defer {
            try? FileManager.default.removeItem(at: root)
            SecItemDelete([
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: "location-encryption-v1",
                kSecUseDataProtectionKeychain as String: true
            ] as CFDictionary)
        }

        let databaseURL = root.appending(path: "trips.sqlite")
        let keyStore = LocationEncryptionKeyStore(service: service)
        let database = try DatabaseManager(databaseURL: databaseURL, locationKeyStore: keyStore)
        let store = TripAttachmentStore(database: database, sessionsRoot: root)
        let start = Date(timeIntervalSinceReferenceDate: 780_000_000)
        var session = Session(id: "fixture-trip", startTime: start, recordingMode: .noMedia)
        let owner = session.id
        try await database.saveSession(session)
        let interrupted = try await store.begin(sessionID: owner, kind: .video)
        let incomplete = try await store.begin(sessionID: owner, kind: .photo)
        let photograph = try await store.begin(sessionID: owner, kind: .photo)
        let fix = fix(at: start.addingTimeInterval(4), accuracy: 8)
        let capture = start.addingTimeInterval(5)
        try await store.stamp(interrupted, at: capture, fixes: [])
        let fixture = try #require(Bundle.main.url(forResource: "synthetic-playback", withExtension: "mp4"))
        try FileManager.default.copyItem(at: fixture, to: store.file(for: interrupted))
        try await store.stamp(photograph, at: capture, fixes: [fix])
        let jpeg = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).jpegData(withCompressionQuality: 1) { context in
            UIColor.black.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }
        try jpeg.write(to: store.file(for: photograph))
        try await store.finish(photograph)
        try await store.save(photograph)

        session.status = "completed"
        session.endTime = start.addingTimeInterval(10)
        try await database.saveSession(session)

        let reopened = try DatabaseManager(databaseURL: databaseURL, locationKeyStore: keyStore)
        let recovered = TripAttachmentStore(database: reopened, sessionsRoot: root)
        try await recovered.recover()
        try await recovered.recover()
        let items = try await reopened.fetchAttachments(sessionID: owner)
        let draft = try #require(items.first { $0.id == interrupted.id })
        let savedPhoto = try #require(items.first { $0.id == photograph.id })
        #expect(items.count == 2)
        #expect(savedPhoto.state == .saved)
        #expect(savedPhoto.placement?.origin == .capture)
        #expect(draft.id == interrupted.id)
        #expect(draft.state == .draft)
        #expect(draft.capturedAt == capture)
        #expect(draft.placement == nil)
        #expect(!FileManager.default.fileExists(atPath: recovered.file(for: incomplete).path))

        try await recovered.save(draft)
        try await recovered.save(draft)
        let manual = TripAttachment.Placement(
            latitude: fix.latitude, longitude: fix.longitude, fixTime: fix.timestamp, origin: .manual
        )
        try await reopened.placeAttachment(draft, placement: manual)
        let saved = try #require(await reopened.fetchAttachments(sessionID: owner).first { $0.id == interrupted.id })
        #expect(saved.state == .saved)
        #expect(saved.capturedAt == capture)
        #expect(saved.placement == manual)

        let ciphertext = try await reopened.dbQueue.read { db in
            try Data.fetchOne(db, sql: "SELECT placement FROM tripAttachment WHERE id = ?",
                              arguments: [interrupted.id.uuidString])
        }
        let encoded = try #require(ciphertext)
        let plaintext = try JSONEncoder().encode(manual)
        #expect(encoded != plaintext)

        try await recovered.discard(saved)
        #expect(!FileManager.default.fileExists(atPath: recovered.file(for: saved).path))
        #expect(try await reopened.fetchAttachments(sessionID: owner).map(\.id) == [photograph.id])
        #expect(FileManager.default.fileExists(atPath: recovered.file(for: photograph).path))
        let retained = try await reopened.fetchSession(id: owner)
        #expect(retained == session)
    }

    private func fix(at date: Date, accuracy: Double) -> TripTraceFix {
        .init(timestamp: date, latitude: 5.601, longitude: -0.21,
              accuracyMetres: accuracy, speedMetresPerSecond: nil, precedingBoundary: nil)
    }
}
