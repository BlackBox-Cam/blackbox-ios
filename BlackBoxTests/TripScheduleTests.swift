import CoreLocation
import Foundation
import Security
import Testing
@testable import BlackBox

@MainActor
struct TripScheduleTests {
    @Test func revisionedSchedulesShareTripClaimWithoutConsumingTheOrdinaryPlan() async throws {
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let service = "blackbox-schedule-test.\(UUID())"
        defer {
            try? FileManager.default.removeItem(at: directory)
            SecItemDelete([
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: "location-encryption-v1",
                kSecUseDataProtectionKeychain as String: true
            ] as CFDictionary)
        }
        let database = try DatabaseManager(
            databaseURL: directory.appending(path: "schedules.sqlite"),
            locationKeyStore: LocationEncryptionKeyStore(service: service)
        )
        let start = PlannedTrip.Endpoint(latitude: 5.55, longitude: -0.20, name: "Origin")
        let end = PlannedTrip.Endpoint(latitude: 5.60, longitude: -0.18, name: "Destination")
        let plan = PlannedTrip(start: start, end: end, requestedMode: .video, automatic: true)
        let zone = try #require(TimeZone(identifier: "Africa/Accra"))
        let due = Date.now.addingTimeInterval(1_800)
        try await database.armPlan(plan)
        let first = try #require(await database.confirmTripSchedule(plan: plan, at: due, timeZone: zone, replacing: nil))
        let second = try #require(await database.confirmTripSchedule(plan: plan, at: due, timeZone: zone, replacing: nil))
        #expect(try await database.fetchTripSchedules().map(\.id) == [first.id, second.id])

        let updated = try #require(await database.confirmTripSchedule(
            plan: plan, at: due.addingTimeInterval(60), timeZone: zone, replacing: first
        ))
        #expect(updated.id == first.id)
        #expect(updated.revision == first.revision + 1)
        #expect(updated.displayTimeZone == zone)
        #expect(try await database.cancelTripSchedule(first) == false)

        let background = Session(startTime: .now, recordingMode: .noMedia, startReason: .automatic)
        #expect(try await database.claimPlan(id: first.plan.id, session: background) == false)
        #expect(try await database.claimPlan(id: updated.plan.id, session: background))
        let duplicate = Session(startTime: .now, recordingMode: .noMedia, startReason: .automatic)
        #expect(try await database.claimPlan(id: updated.plan.id, session: duplicate) == false)
        #expect(try await database.fetchPlan(sessionID: background.id)?.start == start)

        try await database.discardUnstartedSession(id: background.id)
        #expect(try await database.fetchSession(id: background.id) == nil)
        #expect(try await database.claimPlan(id: updated.plan.id, session: duplicate))
        let actual = Date(timeIntervalSince1970: 1_790_000_000)
        #expect(try await database.activateTripSchedule(sessionID: duplicate.id, at: actual) == updated.id)
        #expect(try await database.activateTripSchedule(sessionID: duplicate.id, at: .now) == nil)
        let schedules = try await database.fetchTripSchedules()
        #expect(schedules.last?.status == .started)
        #expect(schedules.last?.actualStart == actual)
        #expect(schedules.last?.scheduledAt == updated.scheduledAt)
        #expect(try await database.fetchArmedPlan() == plan)
        let startEvents = try await database.pendingScheduleEvents()
        let startEvent = try #require(startEvents.first)
        #expect(startEvents.count == 1)
        #expect(startEvent.kind == .start)
        try await database.acknowledgeScheduleEvent(startEvent)
        var completed = duplicate
        completed.status = "completed"
        completed.stopReason = .arrival
        completed.endTime = .now
        try await database.saveSession(completed)
        try await database.saveSession(completed)
        let endEvents = try await database.pendingScheduleEvents()
        #expect(endEvents.count == 1)
        #expect(endEvents.first?.kind == .end)

        #expect(try await database.markTripScheduleMissed(second, conflict: true))
        let automatic = Session(startTime: .now, recordingMode: .video, startReason: .automatic)
        #expect(try await database.claimPlan(id: second.plan.id, session: automatic) == false)
        let manual = Session(startTime: .now, recordingMode: .video, startReason: .manual)
        #expect(try await database.claimPlan(id: second.plan.id, session: manual))
        try await database.discardUnstartedSession(id: manual.id)

        let early = try #require(await database.confirmTripSchedule(
            plan: plan, at: due.addingTimeInterval(120), timeZone: zone, replacing: nil
        ))
        let evaluator = ScheduledTripEvaluator(database: database)
        let now = Date.now
        let clock = ContinuousClock.now
        var offered: [String] = []
        func observe(_ longitude: Double, seconds: Int) async {
            let time = now.addingTimeInterval(Double(seconds))
            let fix = CLLocation(
                coordinate: .init(latitude: start.latitude, longitude: longitude),
                altitude: 0, horizontalAccuracy: 5, verticalAccuracy: 5, timestamp: time
            )
            await evaluator.evaluate(fix: fix, now: time, clock: clock.advanced(by: .seconds(seconds))) {
                offered.append($0.id)
                return true
            }
        }
        for seconds in [0, 4, 8] { await observe(start.longitude, seconds: seconds) }
        #expect(offered.isEmpty)
        await observe(start.longitude + 0.01, seconds: 9)
        for seconds in [10, 14, 18] { await observe(start.longitude, seconds: seconds) }
        #expect(offered == [early.plan.id])
    }
}
