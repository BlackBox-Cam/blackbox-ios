import Foundation
import Security
import Testing
@testable import BlackBox

@MainActor
struct IncidentSuggestionTests {
    @Test func detectsCorroboratedBrakingAndDebouncesDuplicateSignals() {
        var detector = IncidentSignalDetector()
        #expect(detector.evaluate(sample(0, horizontal: 0.1, speed: 12, speedTime: 0)) == nil)
        #expect(detector.evaluate(sample(0.25, horizontal: 0.4, speed: 12, speedTime: 0)) == nil)
        #expect(detector.evaluate(sample(0.5, horizontal: 0.3, speed: 8, speedTime: 0.5)) == .hardBraking)
        #expect(detector.evaluate(sample(0.75, horizontal: 1.5, speed: 8, speedTime: 0.5)) == nil)
        detector.resetContinuity()
        #expect(detector.evaluate(sample(1, horizontal: 1.5, speed: 8, speedTime: 1)) == nil)
    }

    @Test func distinguishesHorizontalImpactFromBumpsAndLooseMounts() {
        var detector = IncidentSignalDetector()
        #expect(detector.evaluate(sample(0, horizontal: 0.3, vertical: 2, speed: 12, speedTime: 0)) == nil)
        #expect(detector.evaluate(sample(0.25, horizontal: 1.7, rotation: 2, speed: 12, speedTime: 0.25)) == nil)
        #expect(detector.evaluate(sample(0.5, horizontal: 1.7, speed: 12, speedTime: 0.5)) == nil)
        detector.resetContinuity()
        #expect(detector.evaluate(sample(5, horizontal: 1.7, speed: 12, speedTime: 1)) == nil)
        #expect(detector.evaluate(sample(5.25, horizontal: 1.7, speed: 12, speedTime: 5.25)) == .impact)
    }

    @Test func keepAndDismissAreDurableAndKeepCreatesOneBookmark() async throws {
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let service = "blackbox-incident-test.\(UUID())"
        defer {
            try? FileManager.default.removeItem(at: directory)
            SecItemDelete([
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: "location-encryption-v1",
                kSecUseDataProtectionKeychain as String: true
            ] as CFDictionary)
        }

        let url = directory.appending(path: "incidents.sqlite")
        let key = LocationEncryptionKeyStore(service: service)
        let database = try DatabaseManager(databaseURL: url, locationKeyStore: key)
        let timestamp = Date(timeIntervalSince1970: 1_770_000_000)
        let session = Session(startTime: timestamp, recordingMode: .video)
        try await database.saveSession(session)
        let kept = TripIncidentSuggestion(id: UUID(), sessionID: session.id, timestamp: timestamp.addingTimeInterval(40),
                                          kind: .hardBraking, position: .init(latitude: 5.6, longitude: -0.22))
        let dismissed = TripIncidentSuggestion(id: UUID(), sessionID: session.id, timestamp: timestamp.addingTimeInterval(55),
                                               kind: .impact, position: nil)
        try await database.saveIncidentSuggestion(kept)
        try await database.saveIncidentSuggestion(dismissed)
        #expect(try await database.fetchIncidentSuggestions(sessionID: session.id) == [kept, dismissed])
        try await database.resolveIncidentSuggestion(kept, keep: true)
        try await database.resolveIncidentSuggestion(kept, keep: true)
        try await database.resolveIncidentSuggestion(dismissed, keep: false)
        try await database.resolveIncidentSuggestion(dismissed, keep: true)

        let reopened = try DatabaseManager(databaseURL: url, locationKeyStore: key)
        #expect(try await reopened.fetchIncidentSuggestions(sessionID: session.id).isEmpty)
        #expect(try await reopened.fetchBookmarks(sessionID: session.id) == [kept.bookmark])
        try await reopened.deleteBookmark(kept.bookmark)
        try await reopened.resolveIncidentSuggestion(kept, keep: true)
        #expect(try await reopened.fetchBookmarks(sessionID: session.id).isEmpty)

        let full = timestamp..<timestamp.addingTimeInterval(80)
        let short = timestamp.addingTimeInterval(37)..<timestamp.addingTimeInterval(42)
        let gap = timestamp..<timestamp.addingTimeInterval(38)
        #expect(kept.footage(in: [full]) == .complete)
        #expect(kept.footage(in: [gap, short]) == .partial)
        #expect(kept.footage(in: [gap]) == .unavailable)
        try await reopened.deleteSession(id: session.id)
        #expect(try await reopened.fetchIncidentSuggestions(sessionID: session.id).isEmpty)
    }

    private func sample(
        _ time: TimeInterval, horizontal: Double, vertical: Double = 0,
        rotation: Double = 0, speed: Double, speedTime: TimeInterval
    ) -> IncidentSignalDetector.Sample {
        .init(uptime: time, horizontalG: horizontal, verticalG: vertical,
              rotationRate: rotation, speed: .init(metresPerSecond: speed, uptime: speedTime))
    }
}
