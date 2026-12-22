import Foundation
import Security
import Testing
@testable import BlackBox

@MainActor
struct TripStopTrackerTests {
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
        await observe(0.009, at: 3, speed: 10)
        #expect(tracker.activeVisit?.departure == nil)
        await observe(0.011, at: 4, speed: 10)
        #expect(tracker.activeVisit?.departure == start.addingTimeInterval(4))
        await observe(0.021, at: 5, speed: 10)
        #expect(tracker.activeVisit == nil)

        await observe(0.05, at: 6, speed: 5)
        for second in [8, 12, 16] {
            await observe(0.05, at: second)
        }
        #expect(tracker.activeVisit?.id == second.id)
        await tracker.finish(at: start.addingTimeInterval(20))
        let visits = try await database.fetchStopVisits(sessionID: session.id)
        #expect(visits.count == 2)
        let firstVisit = try #require(visits.first { $0.id == first.id })
        #expect(firstVisit.resumed)
        #expect(firstVisit.departure == start.addingTimeInterval(4))
        let secondVisit = try #require(visits.first { $0.id == second.id })
        #expect(secondVisit.endedAt == start.addingTimeInterval(20))
        try await database.deleteSession(id: session.id)
        #expect(try await database.fetchStopVisits(sessionID: session.id).isEmpty)
    }
}
