import Foundation
import GRDB
import MapKit
import Security
import Testing
@testable import BlackBox

@MainActor
struct BookmarkPlaybackTests {
    private let start = Date(timeIntervalSinceReferenceDate: 780_000_000)

    @Test func defaultExcerptClampsAndSkipsMissingFootage() throws {
        let timeline = PlaybackTimeline(ranges: [
            time(0)..<time(10), time(20)..<time(50), time(65)..<time(80)
        ])
        let excerpt = try #require(timeline.bookmarkExcerpt(at: time(25), playbackDuration: 55))
        #expect(excerpt == 0...30)
        #expect(timeline.includesGap(in: excerpt, playbackDuration: 55))
        #expect(timeline.bookmarkExcerpt(at: time(15), playbackDuration: 55) == nil)
        #expect(timeline.bookmarkExcerpt(at: time(25), playbackDuration: 0) == nil)
        #expect(timeline.recordedDate(atPlaybackSeconds: 10, playbackDuration: 55) == time(20))
        #expect(timeline.recordedDate(atPlaybackSeconds: 10, playbackDuration: 55, preferPreviousAtBoundary: true) == time(10))
    }

    @Test func routeResolvesOriginalPointsAndKeepsGapsDistinct() throws {
        let fixes = [
            fix(0, second: 0, longitude: 0), fix(1, second: 10, longitude: 0.001),
            fix(2, second: 40, longitude: 0.009), fix(3, second: 50, longitude: 0)
        ]
        let sections = [
            RecordedRoute.Section(id: 0, coordinates: fixes[0...1].map(\.coordinate), lastFixID: 1),
            RecordedRoute.Section(id: 2, coordinates: fixes[2...3].map(\.coordinate), lastFixID: 3)
        ]
        let route = RecordedRoute(fixes: fixes, sections: sections, coverage: .partial, region: MKCoordinateRegion())
        let halfway = try #require(route.playbackCoordinate(at: time(5)))
        #expect(abs(halfway.longitude - 0.0005) < 0.000001)
        #expect(route.playbackCoordinate(at: time(25)) == nil)
        #expect(route.playbackAnchor(near: fixes[0].coordinate, preferredTime: time(49)) == time(50))

        let sparse = RecordedRoute(fixes: fixes, sections: sections, coverage: .checkpoints, region: MKCoordinateRegion())
        #expect(sparse.playbackCoordinate(at: time(5)) == nil)
        #expect(sparse.playbackCoordinate(at: time(10))?.longitude == 0.001)
    }

    @Test func touchBetweenFarApartFixesLandsOnTheLine() throws {
        // 0.009° of longitude at 5.6° N is about 1 km between the two fixes; the touch is 11 m off the line.
        let fixes = [fix(0, second: 0, longitude: 0), fix(1, second: 100, longitude: 0.009)]
        let section = RecordedRoute.Section(id: 0, coordinates: fixes.map(\.coordinate), lastFixID: 1)
        let route = RecordedRoute(fixes: fixes, sections: [section], coverage: .recorded, region: MKCoordinateRegion())
        let middle = CLLocationCoordinate2D(latitude: 5.6001, longitude: 0.0045)

        let time = try #require(route.playbackAnchor(near: middle, preferredTime: nil, within: 40))
        #expect(abs(time.timeIntervalSince(self.time(50))) < 1)
        #expect(route.playbackAnchor(near: middle, preferredTime: nil, within: 5) == nil)
        #expect(route.fix(closestTo: self.time(49))?.id == 0)
        #expect(route.fix(closestTo: self.time(51))?.id == 1)
        #expect(route.fix(closestTo: self.time(500))?.id == 1)
    }

    @Test func recoversIndependentProtectedClipAndKeepsBookmarkWritesIdempotent() async throws {
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let service = "blackbox-bookmark-tests.\(UUID())"
        defer {
            try? FileManager.default.removeItem(at: directory)
            SecItemDelete([
                kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                kSecAttrAccount as String: "location-encryption-v1", kSecUseDataProtectionKeychain as String: true
            ] as CFDictionary)
        }
        let url = directory.appending(path: "test.sqlite")
        let key = LocationEncryptionKeyStore(service: service)
        let database = try DatabaseManager(databaseURL: url, locationKeyStore: key)
        let session = Session(id: "marked-drive", startTime: start, endTime: time(50), status: "completed")
        let owner = session.id
        try await database.saveSession(session)
        let bookmark = TripBookmark(
            id: UUID(), sessionID: owner, timestamp: time(25), origin: .recording,
            position: .init(latitude: 5.6, longitude: -0.21)
        )
        try await database.saveBookmark(bookmark)
        try await database.saveBookmark(bookmark)
        #expect(try await database.fetchBookmarks(sessionID: owner) == [bookmark])
        let protectedID = UUID().uuidString
        let staged = directory.appending(path: "staged.mp4")
        let final = directory.appending(path: "saved.mp4")
        let thumbnail = directory.appending(path: "thumbnail.jpg")
        let clip = EditedClip(
            id: protectedID, sourceSessionIds: "[\"marked-drive\"]", sourceChunkIds: "[\"rear-1\"]",
            filePath: final.path, clipType: "trimmed", startTime: time(20), endTime: time(30),
            durationSeconds: 10, fileSizeBytes: 3, codec: "h264", resolution: "1280x720",
            isProtected: true, sourceRole: .rear
        )
        // Simulate a validated file renamed just before SQLite committed its library record.
        try await database.reserveBookmarkClip(id: protectedID, sessionID: owner)
        let metadata = try JSONEncoder().encode(clip)
        try await database.dbQueue.write { db in
            try db.execute(sql: "UPDATE pendingBookmarkClip SET metadata = ? WHERE id = ?", arguments: [metadata, protectedID])
        }
        try Data([1, 2, 3]).write(to: final)
        try await database.deleteBookmark(bookmark)
        #expect(try await database.fetchBookmarks(sessionID: owner).isEmpty)
        let partialID = UUID().uuidString
        let partial = directory.appending(path: "partial.pending.mp4")
        let unpublished = directory.appending(path: "partial.mp4")
        try await database.reserveBookmarkClip(id: partialID, sessionID: owner)
        try Data([0]).write(to: partial)
        try await database.deleteSession(id: owner)

        let reopened = try DatabaseManager(databaseURL: url, locationKeyStore: key)
        try await reopened.reconcileBookmarkClip(id: protectedID, staged: staged, final: final)
        try await reopened.reconcileBookmarkClip(id: protectedID, staged: staged, final: final)
        try await reopened.reconcileBookmarkClip(id: partialID, staged: partial, final: unpublished)
        #expect(!FileManager.default.fileExists(atPath: partial.path))
        #expect(try await reopened.pendingBookmarkClipIDs().isEmpty)
        let saved = try await reopened.fetchAllClips()
        #expect(saved.count == 1)
        #expect(saved.first?.isProtected == true)
        #expect(saved.first?.sourceRole == .rear)
        #expect(saved.first?.sourceChunkIds == clip.sourceChunkIds)
        try await reopened.autoDeleteClip(id: protectedID, file: final, thumbnail: thumbnail)
        #expect(FileManager.default.fileExists(atPath: final.path))
        try await reopened.setClipProtection(id: protectedID, protected: false)
        try await reopened.autoDeleteClip(id: protectedID, file: final, thumbnail: thumbnail)
        #expect(try await reopened.fetchAllClips().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: final.path))
    }

    private func time(_ second: Double) -> Date { start.addingTimeInterval(second) }

    private func fix(_ id: Int, second: Double, longitude: Double) -> RecordedRoute.Fix {
        .init(id: id, timestamp: time(second), latitude: 5.6, longitude: longitude, speedKmh: nil)
    }
}
