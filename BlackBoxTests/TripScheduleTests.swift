import CoreLocation
import Foundation
import Security
import Testing
@testable import BlackBox

@MainActor
struct TripScheduleTests {
    @Test func schedulesAtTheSameOriginShareAMonitorCondition() {
        let now = Date.now
        func schedule(_ index: Int, longitude: Double, status: TripSchedule.Status = .scheduled) -> TripSchedule {
            let point = PlannedTrip.Endpoint(latitude: 5.6, longitude: longitude, name: "Origin \(index)")
            let plan = PlannedTrip(start: point, end: point, requestedMode: .noMedia)
            return TripSchedule(
                id: "schedule-\(index)", revision: 1, confirmationOrder: Int64(index), confirmedAt: now,
                scheduledAt: now.addingTimeInterval(Double(index)), timeZoneID: "GMT",
                plan: plan, status: status, actualStart: nil, observedOutside: false
            )
        }

        let duplicates = (0..<20).map { schedule($0, longitude: -0.2) }
        let conflict = schedule(20, longitude: -0.1, status: .conflict)
        let distinct = (21...42).map { schedule($0, longitude: Double($0)) }
        let monitored = TripScheduleRegions.monitoredSchedules(duplicates + [conflict] + distinct)
        #expect(monitored.map(\.id) == [duplicates[0].id] + distinct.prefix(18).map(\.id))
    }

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
        #expect(try await database.cancelTripSchedule(early))

        let lateTime = due.addingTimeInterval(180)
        let late = try #require(await database.confirmTripSchedule(plan: plan, at: lateTime, timeZone: zone, replacing: nil))
        // A second past the time: the database keeps dates to the millisecond, so the saved time
        // can read back a fraction later than `lateTime` and the trip wouldn't be due yet.
        await evaluator.evaluate(fix: nil, now: lateTime.addingTimeInterval(1), clock: clock) { _ in
            Issue.record("A due trip with no verified fix must wait.")
            return false
        }
        let waiting = try await database.fetchTripSchedules().first { $0.id == late.id }
        #expect(waiting?.status == .waitingForArrival)

        var lateOffers: [String] = []
        func verifyLate(at seconds: TimeInterval, ownerAvailable: Bool) async {
            let time = lateTime.addingTimeInterval(seconds)
            let fix = CLLocation(
                coordinate: .init(latitude: start.latitude, longitude: start.longitude),
                altitude: 0, horizontalAccuracy: 5, verticalAccuracy: 5, timestamp: time
            )
            await evaluator.evaluate(fix: fix, now: time, clock: clock.advanced(by: .seconds(seconds))) { plan in
                if ownerAvailable { lateOffers.append(plan.id) }
                return ownerAvailable
            }
        }

        for seconds in [1.0, 5, 9] { await verifyLate(at: seconds, ownerAvailable: false) }
        await verifyLate(at: 20, ownerAvailable: true)
        #expect(lateOffers.isEmpty)
        for seconds in [24.0, 28] { await verifyLate(at: seconds, ownerAvailable: true) }
        #expect(lateOffers == [late.plan.id])
        #expect(try await database.cancelTripSchedule(late))

        let overlapTime = lateTime.addingTimeInterval(60)
        let overlap = try #require(await database.confirmTripSchedule(
            plan: plan, at: overlapTime, timeZone: zone, replacing: nil
        ))
        let paused = Session(startTime: overlapTime.addingTimeInterval(-10), status: "paused", recordingMode: .noMedia)
        try await database.saveSession(paused)
        await evaluator.evaluate(fix: nil, now: overlapTime.addingTimeInterval(1), clock: clock) { _ in
            Issue.record("A paused recording owns the trip slot.")
            return false
        }
        let missed = try await database.fetchTripSchedules().first { $0.id == overlap.id }
        #expect(missed?.status == .conflict)
    }
}
