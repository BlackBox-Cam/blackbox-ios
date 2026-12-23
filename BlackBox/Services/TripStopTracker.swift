import CoreLocation
import Foundation
import Observation

@MainActor
@Observable
final class TripStopTracker {
    let sessionID: String
    let stops: [PlannedTrip.Stop]
    private let database: DatabaseManagerProtocol
    private var visits: [TripStopVisit] = []
    private var latestFix: TripTraceFix?
    private var dwell = PlannedTripDwell()
    private var pendingWrite: Task<Void, Never>?
    private var isFinishing = false
    private(set) var saveFailed = false

    init(
        sessionID: String, stops: [PlannedTrip.Stop], database: DatabaseManagerProtocol,
        visits: [TripStopVisit] = []
    ) {
        self.sessionID = sessionID
        self.stops = stops
        self.database = database
        self.visits = visits.sorted { $0.arrivalTime < $1.arrivalTime }
    }

    isolated deinit { pendingWrite?.cancel() }

    var activeVisit: TripStopVisit? { visits.last(where: \.isOpen) }
    var activeStop: PlannedTrip.Stop? { stops.first { $0.id == activeVisit?.id } }
    var nextStop: PlannedTrip.Stop? { stops.first { stop in !visits.contains { $0.id == stop.id } } }

    func visit(for stop: PlannedTrip.Stop) -> TripStopVisit? { visits.first { $0.id == stop.id } }

    /// Metres from the last reliable fix to the next stop, if there is one.
    var distanceToNextStop: Double? {
        guard let stop = nextStop, let fix = latestFix else { return nil }
        return distance(from: fix, latitude: stop.endpoint.latitude, longitude: stop.endpoint.longitude)
    }

    /// Skips the next stop, so the one after it is the stop BlackBox watches for.
    func skipNextStop(at now: Date = .now) async {
        guard !isFinishing, pendingWrite == nil, let stop = nextStop, let fix = latestFix else { return }
        var visit = TripStopVisit(id: stop.id, arrival: fix)
        visit.skippedAt = now
        await save(visit)
    }

    /// Skipping needs a position to record with the stop.
    var canSkip: Bool { nextStop != nil && latestFix != nil && !isFinishing }

    func availableStops(at now: Date) -> [PlannedTrip.Stop] {
        guard activeVisit == nil, let fix = latestFix, isReliable(fix, now: now) else { return [] }
        return stops.filter { stop in
            !visits.contains { $0.id == stop.id } &&
            distance(from: fix, latitude: stop.endpoint.latitude, longitude: stop.endpoint.longitude) <= 1_000
        }
    }

    func receive(_ fix: TripTraceFix, now: Date = .now, clock: ContinuousClock.Instant = .now) async {
        guard !isFinishing, isReliable(fix, now: now),
              latestFix.map({ fix.timestamp > $0.timestamp }) ?? true else { return }
        latestFix = fix
        guard pendingWrite == nil else { return }
        if var visit = activeVisit {
            let metres = distance(from: fix, latitude: visit.arrival.latitude, longitude: visit.arrival.longitude)
            guard metres >= 500, visit.departure == nil || metres >= 1_500 else { return }
            if visit.departure == nil {
                visit.departure = max(visit.arrivalTime, fix.timestamp)
                visit.departureSource = .detected
            }
            if metres >= 1_500 {
                visit.resumed = true
                visit.resumedAt = max(visit.departure ?? visit.arrivalTime, fix.timestamp)
                visit.resumeSource = .detected
            }
            await save(visit)
        } else if let stop = nextStop, dwell.accepts(
            distance: distance(from: fix, latitude: stop.endpoint.latitude, longitude: stop.endpoint.longitude),
            accuracy: fix.accuracyMetres, speed: stationarySpeed(fix),
            fixTime: fix.timestamp, now: now, clock: clock, arrival: true
        ) {
            await save(TripStopVisit(id: stop.id, arrival: fix, arrivalSource: .detected))
        }
    }

    func arrive(id: UUID, at now: Date = .now) async {
        guard !isFinishing, pendingWrite == nil, let fix = latestFix,
              availableStops(at: now).contains(where: { $0.id == id }) else { return }
        await save(TripStopVisit(id: id, arrival: fix, manualArrivalAt: now, arrivalSource: .manual))
    }

    func resume(at now: Date = .now) async {
        guard !isFinishing, pendingWrite == nil, var visit = activeVisit else { return }
        let timestamp = max(visit.arrivalTime, now)
        if visit.departure == nil {
            visit.departure = timestamp
            visit.departureSource = .manual
        }
        visit.resumed = true
        visit.resumedAt = max(visit.departure ?? timestamp, timestamp)
        visit.resumeSource = .manual
        await save(visit)
    }

    func prepareToFinish() async {
        isFinishing = true
        await pendingWrite?.value
    }

    private func save(_ visit: TripStopVisit) async {
        let task = Task { [weak self, database, sessionID] in
            defer { self?.pendingWrite = nil }
            do {
                try await database.saveStopVisit(visit, sessionID: sessionID)
                guard let self else { return }
                if let index = self.visits.firstIndex(where: { $0.id == visit.id }) {
                    self.visits[index] = visit
                } else {
                    self.visits.append(visit)
                    self.dwell = PlannedTripDwell()
                }
                self.saveFailed = false
            } catch {
                self?.saveFailed = true
            }
        }
        pendingWrite = task
        await task.value
    }

    private func stationarySpeed(_ fix: TripTraceFix) -> Double {
        guard let speed = fix.speedMetresPerSecond, (0...1).contains(speed) else { return -1 }
        return speed
    }

    private func isReliable(_ fix: TripTraceFix, now: Date) -> Bool {
        (0...40).contains(fix.accuracyMetres) && (0...10).contains(now.timeIntervalSince(fix.timestamp))
    }

    private func distance(from fix: TripTraceFix, latitude: Double, longitude: Double) -> Double {
        CLLocation(latitude: fix.latitude, longitude: fix.longitude)
            .distance(from: CLLocation(latitude: latitude, longitude: longitude))
    }
}
