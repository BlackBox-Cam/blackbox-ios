import Foundation
import Security
import Testing
@testable import BlackBox

@MainActor
struct Phase2UpgradeBaselineTests {
    @Test func reopensPhase2TripEvidence() async throws {
        try await withDatabaseFixture { databaseURL, keyStore in
            try await verifyTripEvidence(databaseURL: databaseURL, keyStore: keyStore)
        }
    }

    private func verifyTripEvidence(databaseURL: URL, keyStore: LocationEncryptionKeyStore) async throws {
        let start = Date(timeIntervalSinceReferenceDate: 780_000_000)
        let drive = Session(
            id: "phase2-video", startTime: start, endTime: start.addingTimeInterval(30),
            status: "completed", startReason: .manual, stopReason: .manual,
            activeDurationSeconds: 10, distanceCoverage: .partial
        )
        let tracking = Session(id: "phase2-tracking", startTime: start, recordingMode: .noMedia)
        let origin = PlannedTrip.Endpoint(latitude: 5.6, longitude: -0.2, name: "Fixture origin")
        let destination = PlannedTrip.Endpoint(latitude: 5.61, longitude: -0.2, name: "Fixture destination")
        let route = PlannedRoute(
            points: [.init(latitude: 5.6, longitude: -0.2), .init(latitude: 5.61, longitude: -0.2)],
            distanceMetres: 1_200, graphVersion: "synthetic-phase2", durationSeconds: 180
        )
        let claimed = PlannedTrip(
            id: "phase2-claimed", start: origin, end: destination, requestedMode: .noMedia, route: route
        )
        let armed = PlannedTrip(id: "phase2-armed", start: destination, end: origin, requestedMode: .video)
        let chunks = [0, 15].map { offset in
            VideoChunk(
                id: "phase2-chunk-\(offset)", sessionId: drive.id,
                filePath: "/fixture/chunk-\(offset).mp4",
                startTime: start.addingTimeInterval(Double(offset)),
                endTime: start.addingTimeInterval(Double(offset + 5)),
                fileSizeBytes: 51_404, codec: "h264", resolution: "1280x720"
            )
        }
        let clip = EditedClip(
            id: "phase2-clip", sourceSessionIds: "[\"phase2-video\"]", sourceChunkIds: "[\"phase2-chunk-0\"]",
            filePath: "/fixture/clip.mp4", clipType: "trimmed", startTime: start,
            endTime: start.addingTimeInterval(5), durationSeconds: 5, fileSizeBytes: 51_404,
            codec: "h264", resolution: "1280x720", createdAt: start.addingTimeInterval(30)
        )
        let fixes = [
            fix(0, start: start, latitude: 5.6),
            fix(4, start: start, latitude: 5.6004),
            fix(15, start: start, latitude: 5.601, boundary: .pause),
            fix(19, start: start, latitude: 5.6014),
            fix(29, start: start, latitude: 5.602, boundary: .gpsGap)
        ]

        do {
            let baseline = try DatabaseManager(databaseURL: databaseURL, locationKeyStore: keyStore)
            try await baseline.saveSession(drive)
            try await baseline.armPlan(claimed)
            let didClaimPlan = try await baseline.claimPlan(id: claimed.id, session: tracking)
            try #require(didClaimPlan)
            try await baseline.armPlan(armed)
            for chunk in chunks {
                try await baseline.saveVideoChunk(chunk)
            }
            try await baseline.saveEditedClip(clip)
            try await baseline.saveTraceBatch(.init(sessionID: drive.id, sequence: 0, fixes: fixes))
        }

        let reopened = try DatabaseManager(databaseURL: databaseURL, locationKeyStore: keyStore)
        let savedDrive = try await reopened.fetchSession(id: drive.id)
        let savedTracking = try await reopened.fetchSession(id: tracking.id)
        #expect(savedDrive == drive)
        #expect(savedTracking == tracking)
        #expect(try await reopened.fetchPlan(sessionID: tracking.id) == claimed)
        #expect(try await reopened.fetchArmedPlan() == armed)
        let savedClip = try #require(await reopened.fetchEditedClip(id: clip.id))
        #expect(savedClip.sourceSessionIds == clip.sourceSessionIds)
        #expect(savedClip.sourceChunkIds == clip.sourceChunkIds)
        #expect(savedClip.durationSeconds == clip.durationSeconds)

        let savedChunks = try await reopened.fetchVideoChunks(sessionId: drive.id)
        #expect(savedChunks.map(\.id) == chunks.map(\.id))
        let timeline = PlaybackTimeline(chunks: savedChunks)
        #expect(timeline.recordedDuration == 10)
        #expect(timeline.recordedDate(atPlaybackSeconds: 5, playbackDuration: 10) == start.addingTimeInterval(15))

        let batches = try await reopened.fetchTraceBatches(sessionID: drive.id)
        #expect(batches.flatMap(\.fixes) == fixes)
        let distance = try await reopened.fetchTraceDistance(sessionID: drive.id)
        let result = distance.result(isIncomplete: false)
        #expect(result.coverage == .partial)
        #expect((87...91).contains(result.metres))
    }

    @Test func traceRetryIsIdempotentAndConflictingRetryPreservesOriginal() async throws {
        try await withDatabaseFixture { url, keyStore in
            let database = try DatabaseManager(databaseURL: url, locationKeyStore: keyStore)
            let start = Date(timeIntervalSinceReferenceDate: 780_000_000)
            let session = Session(id: "phase2-retry", startTime: start, recordingMode: .noMedia)
            try await database.saveSession(session)
            let batch = TripTraceBatch(
                sessionID: session.id, sequence: 0, fixes: [fix(0, start: start, latitude: 5.6)]
            )
            try await database.saveTraceBatch(batch)
            try await database.saveTraceBatch(batch)

            let conflict = TripTraceBatch(
                sessionID: session.id, sequence: 0, fixes: [fix(0, start: start, latitude: 5.61)]
            )
            await #expect(throws: EncryptedTripTraces.StoreError.conflictingBatch) {
                try await database.saveTraceBatch(conflict)
            }
            let reopened = try DatabaseManager(databaseURL: url, locationKeyStore: keyStore)
            #expect(try await reopened.fetchTraceBatches(sessionID: session.id) == [batch])
        }
    }

    @Test func failedPlanClaimLeavesThePlanArmedForRetry() async throws {
        try await withDatabaseFixture { url, keyStore in
            let database = try DatabaseManager(databaseURL: url, locationKeyStore: keyStore)
            let start = Date(timeIntervalSinceReferenceDate: 780_000_000)
            let plan = PlannedTrip(
                id: "phase2-claim",
                start: .init(latitude: 5.6, longitude: -0.2, name: "Fixture origin"),
                end: .init(latitude: 5.61, longitude: -0.2, name: "Fixture destination"),
                requestedMode: .video
            )
            try await database.armPlan(plan)
            let incompatible = Session(id: "phase2-claim-session", startTime: start, recordingMode: .noMedia)
            await #expect(throws: EncryptedPlannedTrips.PlanError.incompatibleMode) {
                _ = try await database.claimPlan(id: plan.id, session: incompatible)
            }

            let reopened = try DatabaseManager(databaseURL: url, locationKeyStore: keyStore)
            #expect(try await reopened.fetchArmedPlan() == plan)
            let rejectedSession = try await reopened.fetchSession(id: incompatible.id)
            #expect(rejectedSession == nil)

            let compatible = Session(id: incompatible.id, startTime: start)
            let didClaim = try await reopened.claimPlan(id: plan.id, session: compatible)
            try #require(didClaim)
            #expect(try await reopened.fetchArmedPlan() == nil)
            #expect(try await reopened.fetchPlan(sessionID: compatible.id) == plan)
            let sessions = try await reopened.fetchAllSessions()
            #expect(sessions == [compatible])
        }
    }

    private func withDatabaseFixture(
        _ test: @MainActor (URL, LocationEncryptionKeyStore) async throws -> Void
    ) async throws {
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let service = "blackbox-phase2-baseline.\(UUID())"
        defer {
            try? FileManager.default.removeItem(at: directory)
            SecItemDelete([
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: "location-encryption-v1",
                kSecUseDataProtectionKeychain as String: true
            ] as CFDictionary)
        }

        let databaseURL = directory.appending(path: "blackbox.sqlite")
        let keyStore = LocationEncryptionKeyStore(service: service)
        try await test(databaseURL, keyStore)
    }

    private func fix(
        _ seconds: TimeInterval,
        start: Date,
        latitude: Double,
        boundary: TripTraceFix.Boundary? = nil
    ) -> TripTraceFix {
        TripTraceFix(
            timestamp: start.addingTimeInterval(seconds), latitude: latitude, longitude: -0.2,
            accuracyMetres: 5, speedMetresPerSecond: 10, precedingBoundary: boundary
        )
    }
}
