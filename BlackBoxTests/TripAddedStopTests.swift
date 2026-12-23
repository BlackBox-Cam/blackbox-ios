import Foundation
import Security
import Testing
@testable import BlackBox

@MainActor
struct TripAddedStopTests {
    private static func stop(_ name: String, _ longitude: Double = 0) -> PlannedTrip.Stop {
        PlannedTrip.Stop(id: UUID(), endpoint: .init(latitude: 0, longitude: longitude, name: name))
    }

    @Test func addedStopsGoBeforeTheStopThatWasNextInTheOrderTheyWereAdded() {
        let start = Date(timeIntervalSince1970: 1_770_000_000)
        let first = Self.stop("First"), second = Self.stop("Second")
        let x = TripAddedStop(id: UUID(), endpoint: .init(latitude: 0, longitude: 1, name: "X"), addedAt: start.addingTimeInterval(60), before: second.id)
        let y = TripAddedStop(id: UUID(), endpoint: .init(latitude: 0, longitude: 2, name: "Y"), addedAt: start.addingTimeInterval(120), before: second.id)
        let z = TripAddedStop(id: UUID(), endpoint: .init(latitude: 0, longitude: 3, name: "Z"), addedAt: start.addingTimeInterval(180), before: nil)

        // Stored in any order, they come back in the order of the trip.
        let names = TripAddedStop.itinerary(planned: [first, second], added: [z, y, x]).map(\.endpoint.name)

        #expect(names == ["First", "X", "Y", "Second", "Z"])
    }

    @Test func aStopAheadBecomesTheNextStopAndSurvivesReopening() async throws {
        let url = URL.temporaryDirectory.appending(path: UUID().uuidString + ".sqlite")
        let service = "blackbox-added-stop-tests.\(UUID())"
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
        let first = Self.stop("First", 0.05), second = Self.stop("Second", 0.1)
        let tracker = TripStopTracker(sessionID: session.id, stops: [first, second], database: database)

        let shop = PlannedTrip.Endpoint(latitude: 0, longitude: 0.02, name: "Shop")
        await tracker.addStop(shop, at: start)

        let order = tracker.stops.map(\.endpoint.name)
        #expect(order == ["Shop", "First", "Second"])
        #expect(tracker.nextStop?.endpoint == shop)
        let isAdded = tracker.nextStop.map(tracker.isAdded) ?? false
        #expect(isAdded)

        let stored = try await database.fetchAddedStops(sessionID: session.id)
        #expect(stored.count == 1)
        let reopened = TripStopTracker(sessionID: session.id, stops: [first, second], database: database, added: stored)
        let reopenedOrder = reopened.stops.map(\.endpoint.name)
        #expect(reopenedOrder == ["Shop", "First", "Second"])
    }

    @Test func aTripWithoutAPlanTakesTheFirstStopAndThePlanStopsArrivingLater() async throws {
        let url = URL.temporaryDirectory.appending(path: UUID().uuidString + ".sqlite")
        let service = "blackbox-added-stop-tests.\(UUID())"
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
        let tracker = TripStopTracker(sessionID: session.id, stops: [], database: database)

        await tracker.addStop(.init(latitude: 0, longitude: 0.02, name: "Shop"), at: start)
        // The plan's own stops reach the tracker after the driver added one.
        tracker.adoptPlannedStops([Self.stop("Planned", 0.05)])

        let order = tracker.stops.map(\.endpoint.name)
        #expect(order == ["Planned", "Shop"])
    }

    @Test func noStopIsAddedOnceTheTripHasEnded() async throws {
        let url = URL.temporaryDirectory.appending(path: UUID().uuidString + ".sqlite")
        let service = "blackbox-added-stop-tests.\(UUID())"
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
        var session = Session(startTime: start, recordingMode: .noMedia)
        session.endTime = start.addingTimeInterval(600)
        try await database.saveSession(session)

        let stop = TripAddedStop(id: UUID(), endpoint: .init(latitude: 0, longitude: 0, name: "Late"), addedAt: start, before: nil)
        try await database.saveAddedStop(stop, visit: nil, sessionID: session.id)

        let stored = try await database.fetchAddedStops(sessionID: session.id)
        #expect(stored.isEmpty)
    }
}

@MainActor
struct TripStopCheckInTimingTests {
    /// The stop card asks with the time of its last once-a-second refresh, which can be just
    /// before a fix that has arrived since. The check-in must not flicker off for that.
    @Test func aFixJustAfterTheScreensRefreshStillAllowsCheckIn() async throws {
        let url = URL.temporaryDirectory.appending(path: UUID().uuidString + ".sqlite")
        let service = "blackbox-check-in-tests.\(UUID())"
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
        let stop = PlannedTrip.Stop(id: UUID(), endpoint: .init(latitude: 0, longitude: 0.002, name: "Near"))
        let tracker = TripStopTracker(sessionID: session.id, stops: [stop], database: database)
        let fix = TripTraceFix(timestamp: start, latitude: 0, longitude: 0,
                               accuracyMetres: 5, speedMetresPerSecond: 0, precedingBoundary: nil)
        await tracker.receive(fix, now: start)

        let refreshedJustBefore = tracker.availableStops(at: start.addingTimeInterval(-0.4)).map(\.id)
        let refreshedAfter = tracker.availableStops(at: start.addingTimeInterval(0.6)).map(\.id)
        let longStale = tracker.availableStops(at: start.addingTimeInterval(30)).map(\.id)

        #expect(refreshedJustBefore == [stop.id])
        #expect(refreshedAfter == [stop.id])
        #expect(longStale.isEmpty)
    }
}
