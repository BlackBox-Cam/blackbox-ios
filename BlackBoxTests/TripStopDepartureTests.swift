import Foundation
import Security
import Testing
@testable import BlackBox

/// Leaving a stop at 200 m and resuming at 500 m only while driving (15 km/h or faster), and
/// resuming by arriving at the next stop. 0.001° of longitude at the equator is about 111 m.
@MainActor
struct TripStopDepartureTests {
    private final class Harness {
        let url = URL.temporaryDirectory.appending(path: UUID().uuidString + ".sqlite")
        let service = "blackbox-stop-departure.\(UUID())"
        let start = Date(timeIntervalSince1970: 1_770_000_000)
        let clock = ContinuousClock.now
        var database: DatabaseManager!
        var tracker: TripStopTracker!

        deinit {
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
    }

    private func makeTrip(stops: [PlannedTrip.Stop]) async throws -> Harness {
        let harness = Harness()
        harness.database = try DatabaseManager(
            databaseURL: harness.url, locationKeyStore: LocationEncryptionKeyStore(service: harness.service)
        )
        let session = Session(startTime: harness.start, recordingMode: .noMedia)
        try await harness.database.saveSession(session)
        harness.tracker = TripStopTracker(sessionID: session.id, stops: stops, database: harness.database)
        return harness
    }

    private func observe(_ harness: Harness, _ longitude: Double, at seconds: Int, speed: Double?) async {
        let time = harness.start.addingTimeInterval(Double(seconds))
        let fix = TripTraceFix(timestamp: time, latitude: 0, longitude: longitude,
                               accuracyMetres: 4, speedMetresPerSecond: speed, precedingBoundary: nil)
        await harness.tracker.receive(fix, now: time, clock: harness.clock.advanced(by: .seconds(seconds)))
    }

    private static func stop(_ name: String, _ longitude: Double) -> PlannedTrip.Stop {
        PlannedTrip.Stop(id: UUID(), endpoint: .init(latitude: 0, longitude: longitude, name: name))
    }

    @Test func walkingAwayFromTheStopNeverCountsAsLeaving() async throws {
        let first = Self.stop("First", 0)
        let harness = try await makeTrip(stops: [first, Self.stop("Second", 0.05)])
        await observe(harness, 0, at: 1, speed: 0)
        await harness.tracker.arrive(id: first.id, at: harness.start.addingTimeInterval(1))

        // 330 m then 660 m away at 5 km/h.
        await observe(harness, 0.003, at: 240, speed: 1.4)
        await observe(harness, 0.006, at: 480, speed: 1.4)

        let visit = harness.tracker.activeVisit
        #expect(visit?.id == first.id)
        #expect(visit?.departure == nil)
    }

    @Test func aFixWithoutASpeedUsesTheSpeedSinceThePreviousFix() async throws {
        let first = Self.stop("First", 0)
        let harness = try await makeTrip(stops: [first, Self.stop("Second", 0.05)])
        await observe(harness, 0, at: 1, speed: 0)
        await harness.tracker.arrive(id: first.id, at: harness.start.addingTimeInterval(1))

        // 110 m in 3 s (130 km/h), then 330 m: leaves the stop although no fix reports a speed.
        await observe(harness, 0.001, at: 4, speed: nil)
        await observe(harness, 0.003, at: 6, speed: nil)

        let departure = harness.tracker.activeVisit?.departure
        #expect(departure == harness.start.addingTimeInterval(6))
    }

    @Test func arrivingAtANearbyNextStopResumesTheTripThere() async throws {
        let first = Self.stop("First", 0)
        let second = Self.stop("Second", 0.003)
        let harness = try await makeTrip(stops: [first, second])
        await observe(harness, 0, at: 1, speed: 0)
        await harness.tracker.arrive(id: first.id, at: harness.start.addingTimeInterval(1))

        // Drive off (left at 220 m), then park at the second stop, 330 m away: under 500 m.
        await observe(harness, 0.002, at: 20, speed: 8)
        #expect(harness.tracker.activeVisit?.departure != nil)
        for seconds in [30, 34, 38, 42] {
            await observe(harness, 0.003, at: seconds, speed: 0)
        }

        let active = harness.tracker.activeVisit
        #expect(active?.id == second.id)
        let firstVisit = harness.tracker.visit(for: first)
        #expect(firstVisit?.resumed == true)
        #expect(firstVisit?.resumeSource == .detected)
    }
}
