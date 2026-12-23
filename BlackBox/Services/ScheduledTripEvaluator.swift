import CoreLocation
import Foundation

/// Evaluates confirmed schedules while iOS is running the app. Arrival evidence is tied to a revision.
@MainActor
final class ScheduledTripEvaluator {
    private let database: DatabaseManagerProtocol
    private let regionsChanged: @MainActor () async -> Void
    private let reminders = TripScheduleReminders()
    private var dwells: [String: PlannedTripDwell] = [:]
    private var lastFixes: [String: Date] = [:]
    private var verifiedArrivals: Set<String> = []
    private var isEvaluating = false

    init(database: DatabaseManagerProtocol, regionsChanged: @escaping @MainActor () async -> Void = {}) {
        self.database = database
        self.regionsChanged = regionsChanged
    }

    func evaluate(
        fix: CLLocation?, now: Date = .now, clock: ContinuousClock.Instant = .now,
        offer: (PlannedTrip) async -> Bool
    ) async {
        guard !isEvaluating else { return }
        isEvaluating = true
        defer { isEvaluating = false }
        guard let schedules = try? await database.fetchTripSchedules() else { return }
        let ids = Set(schedules.filter { $0.status.isEditable }.map { $0.plan.id })
        dwells = dwells.filter { ids.contains($0.key) }
        lastFixes = lastFixes.filter { ids.contains($0.key) }
        verifiedArrivals.formIntersection(ids)

        for schedule in schedules {
            guard !Task.isCancelled else { return }
            guard schedule.status == .scheduled || schedule.status == .waitingForArrival else { continue }
            let due = now.timeIntervalSince(schedule.scheduledAt) >= 0
            if due, schedule.status == .scheduled,
               (try? await database.tripWasActive(at: schedule.scheduledAt)) == true {
                await markMissed(schedule, conflict: true)
                continue
            }
            guard let fix, (0...40).contains(fix.horizontalAccuracy),
                  (0...10).contains(now.timeIntervalSince(fix.timestamp)) else {
                if due, schedule.status == .scheduled { await markMissed(schedule, conflict: false) }
                continue
            }

            guard due || fix.timestamp.timeIntervalSince(schedule.confirmedAt) >= 0 else { continue }
            let origin = schedule.plan.start
            let distance = fix.distance(from: CLLocation(latitude: origin.latitude, longitude: origin.longitude))
            let inside = distance + fix.horizontalAccuracy <= PlannedTripDwell.radius
            recordArrivalEvidence(schedule, fix: fix, distance: distance, inside: inside, now: now, clock: clock)
            let verified = verifiedArrivals.contains(schedule.plan.id)

            if !inside {
                if !due, !schedule.observedOutside, distance - fix.horizontalAccuracy > PlannedTripDwell.radius {
                    try? await database.recordScheduleOutside(true, for: schedule)
                }
                if due, schedule.status == .scheduled { await markMissed(schedule, conflict: false) }
                continue
            }
            if schedule.status == .waitingForArrival {
                if verified, await offer(schedule.plan) { return }
            } else if due {
                if await offer(schedule.plan) { return }
                await markMissed(schedule, conflict: false)
            } else if schedule.observedOutside, verified {
                if await offer(schedule.plan) { return }
                try? await database.recordScheduleOutside(false, for: schedule)
                verifiedArrivals.remove(schedule.plan.id)
                dwells.removeValue(forKey: schedule.plan.id)
            }
        }
    }

    private func recordArrivalEvidence(
        _ schedule: TripSchedule, fix: CLLocation, distance: Double, inside: Bool,
        now: Date, clock: ContinuousClock.Instant
    ) {
        let id = schedule.plan.id
        let previous = lastFixes[id]
        guard previous.map({ fix.timestamp > $0 }) ?? true else { return }
        lastFixes[id] = fix.timestamp
        if !inside || previous.map({ fix.timestamp.timeIntervalSince($0) > 5 }) == true {
            verifiedArrivals.remove(id)
        }
        var dwell = dwells[id] ?? PlannedTripDwell()
        if dwell.accepts(distance: distance, accuracy: fix.horizontalAccuracy, speed: fix.speed,
                         fixTime: fix.timestamp, now: now, clock: clock, arrival: false) {
            verifiedArrivals.insert(id)
        }
        dwells[id] = dwell
    }

    private func markMissed(_ schedule: TripSchedule, conflict: Bool) async {
        if (try? await database.markTripScheduleMissed(schedule, conflict: conflict)) == true {
            reminders.cancel(scheduleID: schedule.id)
            if conflict { await regionsChanged() }
        }
    }
}
