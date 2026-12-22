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

    init(sessionID: String, stops: [PlannedTrip.Stop], database: DatabaseManagerProtocol) {
        self.sessionID = sessionID
        self.stops = stops
        self.database = database
    }

    isolated deinit { pendingWrite?.cancel() }

    var activeVisit: TripStopVisit? { visits.last { !$0.resumed && $0.endedAt == nil } }
    var activeStop: PlannedTrip.Stop? { stops.first { $0.id == activeVisit?.id } }
    var nextStop: PlannedTrip.Stop? { stops.first { stop in !visits.contains { $0.id == stop.id } } }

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
            visit.departure = visit.departure ?? fix.timestamp
            visit.resumed = metres >= 1_500
            await save(visit)
        } else if let stop = nextStop, dwell.accepts(
            distance: distance(from: fix, latitude: stop.endpoint.latitude, longitude: stop.endpoint.longitude),
            accuracy: fix.accuracyMetres, speed: stationarySpeed(fix),
            fixTime: fix.timestamp, now: now, clock: clock, arrival: true
        ) {
            await save(TripStopVisit(id: stop.id, arrival: fix))
        }
    }

    func arrive(id: UUID, at now: Date = .now) async {
        guard !isFinishing, pendingWrite == nil, let fix = latestFix,
              availableStops(at: now).contains(where: { $0.id == id }) else { return }
        await save(TripStopVisit(id: id, arrival: fix))
    }

    func resume(at now: Date = .now) async {
        guard !isFinishing, pendingWrite == nil, var visit = activeVisit else { return }
        visit.departure = visit.departure ?? max(visit.arrival.timestamp, now)
        visit.resumed = true
        await save(visit)
    }

    func finish(at date: Date) async {
        isFinishing = true
        await pendingWrite?.value
        guard var visit = activeVisit else { return }
        visit.endedAt = max(visit.arrival.timestamp, date)
        await save(visit)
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
