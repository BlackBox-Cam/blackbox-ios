import CoreLocation
import Foundation
import Security
import Testing
@testable import BlackBox

@MainActor
struct TripStopTrackerTests {
    @Test(arguments: [TripRecordingMode.noMedia, .video])
    func recoversAnOpenVisitWithoutReplacingTheTrip(mode: TripRecordingMode) async throws {
        let url = URL.temporaryDirectory.appending(path: UUID().uuidString + ".sqlite")
        let service = "blackbox-stop-recovery.\(UUID())"
        defer {
            for suffix in ["", "-wal", "-shm"] {
                try? FileManager.default.removeItem(atPath: url.path + suffix)
            }
            SecItemDelete([
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: "location-encryption-v1",
                kSecUseDataProtectionKeychain as String: true
            ] as CFDictionary)
        }
        let key = LocationEncryptionKeyStore(service: service)
        let original = try DatabaseManager(databaseURL: url, locationKeyStore: key)
        let start = Date(timeIntervalSince1970: 1_770_000_000)
        let session = Session(startTime: start, recordingMode: mode, activeDurationSeconds: 20)
        let origin = PlannedTrip.Endpoint(latitude: 0, longitude: 0, name: "Origin")
        let stop = PlannedTrip.Stop(id: UUID(), endpoint: .init(latitude: 0, longitude: 0.002, name: "Stop"))
        let plan = PlannedTrip(start: origin, end: origin, requestedMode: mode, stops: [stop])
        try await original.armPlan(plan)
        #expect(try await original.claimPlan(id: plan.id, session: session))
        let fix = TripTraceFix(timestamp: start.addingTimeInterval(20), latitude: 0, longitude: 0.002,
                              accuracyMetres: 4, speedMetresPerSecond: 0, precedingBoundary: nil)
        try await original.saveTraceBatch(.init(sessionID: session.id, sequence: 0, fixes: [fix]))
        // Legacy payloads do not contain provenance or a separate manual check-in timestamp.
        let legacyVisit = TripStopVisit(id: stop.id, arrival: fix)
        try await original.saveStopVisit(legacyVisit, sessionID: session.id)

        let reopened = try DatabaseManager(databaseURL: url, locationKeyStore: key)
        let recovery = CrashRecoveryService(database: reopened)
        let firstRecovery = await recovery.recoverIfNeeded()
        let recovered = try #require(firstRecovery)
        #expect(recovered.session.id == session.id)
        #expect(recovered.session.status == "paused")
        #expect(recovered.session.endTime == nil)
        #expect(recovered.session.lastRecordedAt == fix.timestamp)
        #expect(recovered.session.activeDurationSeconds == 20)
        #expect(recovered.plan == plan)
        #expect(recovered.visits == [legacyVisit])
        let secondRecovery = await recovery.recoverIfNeeded()
        #expect(secondRecovery?.session == recovered.session)

        let tracker = TripStopTracker(sessionID: session.id, stops: plan.stops, database: reopened, visits: recovered.visits)
        #expect(tracker.activeVisit?.arrivalTime == fix.timestamp)
        let at = Date.now
        await tracker.resume(at: at)
        #expect(tracker.activeVisit == nil)
        let persisted = try await reopened.fetchStopVisits(sessionID: session.id)
        let manual = try #require(persisted.first)
        #expect(manual.departureSource == .manual)
        #expect(manual.resumeSource == .manual)
        #expect(manual.departure == at)

        let recorder = TripTraceRecorder(recovering: recovered, database: reopened)
        let updates = AsyncStream<LocationTraceUpdate>.makeStream()
        recorder.start(updates: updates.stream)
        recorder.resume(at: at)
        let resumedFix = CLLocation(
            coordinate: .init(latitude: 0, longitude: 0.02), altitude: 0,
            horizontalAccuracy: 4, verticalAccuracy: 4, timestamp: at
        )
        updates.continuation.yield(.init(sequence: 0, locations: [resumedFix]))
        for _ in 0..<50 {
            if recorder.latestAcceptedFix?.longitude == 0.02 { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        let trace = await recorder.finish()
        #expect(trace.incomplete)
        #expect(trace.distance.metres == 0)
        let batches = try await reopened.fetchTraceBatches(sessionID: session.id)
        #expect(batches.map(\.sequence) == [0, 1])
        #expect(batches.last?.fixes.first?.precedingBoundary == .gpsGap)
    }

    @Test func skippingAStopWatchesForTheNextOneAndPersists() async throws {
        let url = URL.temporaryDirectory.appending(path: UUID().uuidString + ".sqlite")
        let service = "blackbox-stop-tests.\(UUID())"
        defer {
            for suffix in ["", "-wal", "-shm"] {
                try? FileManager.default.removeItem(atPath: url.path + suffix)
            }
            SecItemDelete([
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: "location-encryption-v1",
                kSecUseDataProtectionKeychain as String: true
            ] as CFDictionary)
        }
        let database = try DatabaseManager(databaseURL: url, locationKeyStore: LocationEncryptionKeyStore(service: service))
        let start = Date(timeIntervalSince1970: 1_770_000_000)
        let session = Session(startTime: start, recordingMode: .noMedia)
        try await database.saveSession(session)
        let first = PlannedTrip.Stop(id: UUID(), endpoint: .init(latitude: 0, longitude: 0, name: "First"))
        let second = PlannedTrip.Stop(id: UUID(), endpoint: .init(latitude: 0, longitude: 0.05, name: "Second"))
        let tracker = TripStopTracker(sessionID: session.id, stops: [first, second], database: database)

        #expect(!tracker.canSkip)
        let fix = TripTraceFix(timestamp: start, latitude: 0, longitude: 0.02,
                               accuracyMetres: 4, speedMetresPerSecond: 10, precedingBoundary: nil)
        await tracker.receive(fix, now: start)
        #expect(tracker.canSkip)
        await tracker.skipNextStop(at: start)

        #expect(tracker.nextStop?.id == second.id)
        #expect(tracker.activeVisit == nil)
        #expect(tracker.availableStops(at: start).allSatisfy { $0.id != first.id })
        let visits = try await database.fetchStopVisits(sessionID: session.id)
        #expect(visits.count == 1)
        #expect(visits.first?.isSkipped == true)
        #expect(visits.first?.isOpen == false)
    }

    @Test func persistsDwellFromObservedArrivalAndAdvancesOnlyOnce() async throws {
        let url = URL.temporaryDirectory.appending(path: UUID().uuidString + ".sqlite")
        let service = "blackbox-stop-tests.\(UUID())"
        defer {
            for suffix in ["", "-wal", "-shm"] {
                try? FileManager.default.removeItem(atPath: url.path + suffix)
            }
            SecItemDelete([
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: "location-encryption-v1",
                kSecUseDataProtectionKeychain as String: true
            ] as CFDictionary)
        }
        let database = try DatabaseManager(databaseURL: url, locationKeyStore: LocationEncryptionKeyStore(service: service))
        let start = Date(timeIntervalSince1970: 1_770_000_000)
        let clock = ContinuousClock.now
        let session = Session(startTime: start, recordingMode: .noMedia)
        try await database.saveSession(session)
        let first = PlannedTrip.Stop(id: UUID(), endpoint: .init(latitude: 0, longitude: 0, name: "First"))
        let second = PlannedTrip.Stop(id: UUID(), endpoint: .init(latitude: 0, longitude: 0.05, name: "Second"))
        let tracker = TripStopTracker(sessionID: session.id, stops: [first, second], database: database)

        func observe(_ longitude: Double, at seconds: Int, speed: Double = 0) async {
            let time = start.addingTimeInterval(Double(seconds))
            let fix = TripTraceFix(timestamp: time, latitude: 0, longitude: longitude,
                                  accuracyMetres: 4, speedMetresPerSecond: speed, precedingBoundary: nil)
            await tracker.receive(fix, now: time, clock: clock.advanced(by: .seconds(seconds)))
        }

        await observe(0.01, at: 1)
        await tracker.arrive(id: first.id, at: start.addingTimeInterval(1))
        #expect(tracker.activeVisit == nil)
        await observe(0.006, at: 2)
        await tracker.arrive(id: first.id, at: start.addingTimeInterval(2))
        #expect(tracker.activeVisit?.arrival.longitude == 0.006)
        // About 110 m, 330 m and 610 m from where you arrived, driving at 36 km/h.
        await observe(0.007, at: 3, speed: 10)
        #expect(tracker.activeVisit?.departure == nil)
        await observe(0.009, at: 4, speed: 10)
        #expect(tracker.activeVisit?.departure == start.addingTimeInterval(4))
        #expect(tracker.activeVisit?.resumed == false)
        await observe(0.0115, at: 5, speed: 10)
        #expect(tracker.activeVisit == nil)

        await observe(0.05, at: 6, speed: 5)
        for second in [8, 12, 16] {
            await observe(0.05, at: second)
        }
        #expect(tracker.activeVisit?.id == second.id)
        await tracker.prepareToFinish()
        var completed = session
        completed.status = "completed"
        completed.endTime = start.addingTimeInterval(20)
        try await database.saveSession(completed)
        let visits = try await database.fetchStopVisits(sessionID: session.id)
        #expect(visits.count == 2)
        let firstVisit = try #require(visits.first { $0.id == first.id })
        #expect(firstVisit.resumed)
        #expect(firstVisit.arrivalSource == .manual)
        #expect(firstVisit.departureSource == .detected)
        #expect(firstVisit.resumeSource == .detected)
        #expect(firstVisit.resumedAt == start.addingTimeInterval(5))
        #expect(firstVisit.departure == start.addingTimeInterval(4))
        let secondVisit = try #require(visits.first { $0.id == second.id })
        #expect(secondVisit.arrivalSource == .detected)
        #expect(secondVisit.endedAt == start.addingTimeInterval(20))
        try await database.deleteSession(id: session.id)
        #expect(try await database.fetchStopVisits(sessionID: session.id).isEmpty)
    }
}
