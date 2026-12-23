import CoreLocation
import Foundation
import Observation

@MainActor
@Observable
final class TripStopTracker {
    let sessionID: String
    /// Planned stops and stops added during the trip, in itinerary order.
    private(set) var stops: [PlannedTrip.Stop]
    private var plannedStops: [PlannedTrip.Stop]
    private(set) var addedStops: [TripAddedStop]
    /// Naming the place for Stop here can take a few seconds.
    private(set) var isAddingStop = false
    private let database: DatabaseManagerProtocol
    private var visits: [TripStopVisit] = []
    private var latestFix: TripTraceFix?
    private var dwell = PlannedTripDwell()
    private var pendingWrite: Task<Void, Never>?
    private var isFinishing = false
    private(set) var saveFailed = false

    init(
        sessionID: String, stops: [PlannedTrip.Stop], database: DatabaseManagerProtocol,
        visits: [TripStopVisit] = [], added: [TripAddedStop] = []
    ) {
        self.sessionID = sessionID
        self.plannedStops = stops
        self.addedStops = added
        self.stops = TripAddedStop.itinerary(planned: stops, added: added)
        self.database = database
        self.visits = visits.sorted { $0.arrivalTime < $1.arrivalTime }
    }

    isolated deinit { pendingWrite?.cancel() }

    var activeVisit: TripStopVisit? { visits.last(where: \.isOpen) }
    func isAdded(_ stop: PlannedTrip.Stop) -> Bool { addedStops.contains { $0.id == stop.id } }

    /// A tracker made for an added stop before the plan's own stops reached it takes them here.
    func adoptPlannedStops(_ planned: [PlannedTrip.Stop]) {
        guard plannedStops.isEmpty, !planned.isEmpty else { return }
        plannedStops = planned
        stops = TripAddedStop.itinerary(planned: planned, added: addedStops)
    }

    /// The trip's latest position, for a tracker made after the trip started.
    func seed(_ fix: TripTraceFix, now: Date = .now) {
        guard latestFix == nil, isReliable(fix, now: now) else { return }
        latestFix = fix
    }

    // MARK: Adding stops during the trip

    /// Stop here needs a recent position and no stop already in progress.
    var canStopHere: Bool {
        guard let latestFix, Date.now.timeIntervalSince(latestFix.timestamp) <= 30 else { return false }
        return activeVisit == nil && !isFinishing && !isAddingStop && pendingWrite == nil
    }

    var canAddStop: Bool { !isFinishing && !isAddingStop && pendingWrite == nil }

    /// Makes where you are now a stop and checks in to it, as if you had planned it.
    func stopHere(at now: Date = .now) async {
        guard canStopHere, let fix = latestFix, now.timeIntervalSince(fix.timestamp) <= 30 else { return }
        isAddingStop = true
        defer { isAddingStop = false }
        let endpoint = await Self.place(at: fix, fallbackTime: now)
        guard !isFinishing, activeVisit == nil else { return }
        let added = TripAddedStop(id: UUID(), endpoint: endpoint, addedAt: now, before: nextStop?.id)
        let visit = TripStopVisit(id: added.id, arrival: fix, manualArrivalAt: now, arrivalSource: .manual)
        await save(added, visit: visit)
    }

    /// Adds a place ahead as the next stop. BlackBox then watches for it like a planned stop.
    func addStop(_ endpoint: PlannedTrip.Endpoint, at now: Date = .now) async {
        guard canAddStop, endpoint.isValid else { return }
        isAddingStop = true
        defer { isAddingStop = false }
        let added = TripAddedStop(id: UUID(), endpoint: endpoint, addedAt: now, before: nextStop?.id)
        await save(added, visit: nil)
    }

    /// The place's name, or "Stop at 14:32" when it can't be found within five seconds.
    private static func place(at fix: TripTraceFix, fallbackTime: Date) async -> PlannedTrip.Endpoint {
        let fallback = PlannedTrip.Endpoint(
            latitude: fix.latitude, longitude: fix.longitude,
            name: "Stop at \(DisplayFormatting.timeOfDay(fallbackTime))"
        )
        // Whichever finishes first wins: the lookup, or five seconds passing.
        let race = FirstResult<PlannedTrip.Endpoint>()
        let location = CLLocation(latitude: fix.latitude, longitude: fix.longitude)
        let lookup = Task { race.finish(await PlannedEndpointLookup.endpoint(at: location)) }
        let timer = Task {
            try? await Task.sleep(for: .seconds(5))
            race.finish(nil)
        }
        let named = await race.value()
        lookup.cancel()
        timer.cancel()
        guard let named, named.isValid else { return fallback }
        // The lookup falls back to coordinates; a time reads better in the trip's stops.
        let coordinates = DisplayFormatting.coordinate(latitude: fix.latitude, longitude: fix.longitude)
        return named.name == coordinates ? fallback : named
    }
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

    /// Straight-line distance from where you arrived at which you've left the stop.
    static let leftStopMetres: Double = 200
    /// Straight-line distance from where you arrived at which the trip resumes by itself.
    static let resumeMetres: Double = 500
    /// 15 km/h: faster than walking or running, so carrying the phone away from a parked car
    /// never counts as driving off.
    static let drivingSpeed: Double = 15 / 3.6

    func receive(_ fix: TripTraceFix, now: Date = .now, clock: ContinuousClock.Instant = .now) async {
        guard !isFinishing, isReliable(fix, now: now),
              latestFix.map({ fix.timestamp > $0.timestamp }) ?? true else { return }
        let previous = latestFix
        latestFix = fix
        guard pendingWrite == nil else { return }
        if var visit = activeVisit {
            let original = visit
            let metres = distance(from: fix, latitude: visit.arrival.latitude, longitude: visit.arrival.longitude)
            // Leaving and resuming count only while driving, 200 m and 500 m from where you arrived.
            if metres >= Self.leftStopMetres, isDriving(fix, after: previous) {
                if visit.departure == nil {
                    visit.departure = max(visit.arrivalTime, fix.timestamp)
                    visit.departureSource = .detected
                }
                if metres >= Self.resumeMetres {
                    visit.resumed = true
                    visit.resumedAt = max(visit.departure ?? visit.arrivalTime, fix.timestamp)
                    visit.resumeSource = .detected
                }
            }
            if visit != original {
                await save(visit)
                return
            }
            // Once you've left, parking at the next stop resumes the trip and checks in there,
            // even when it's closer than 500 m.
            if visit.departure != nil, let stop = nextStop, dwell.accepts(
                distance: distance(from: fix, latitude: stop.endpoint.latitude, longitude: stop.endpoint.longitude),
                accuracy: fix.accuracyMetres, speed: stationarySpeed(fix),
                fixTime: fix.timestamp, now: now, clock: clock, arrival: true
            ) {
                visit.resumed = true
                visit.resumedAt = max(visit.departure ?? visit.arrivalTime, fix.timestamp)
                visit.resumeSource = .detected
                await save(visit)
                guard !saveFailed else { return }
                await save(TripStopVisit(id: stop.id, arrival: fix, arrivalSource: .detected))
            }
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

    private func save(_ added: TripAddedStop, visit: TripStopVisit?) async {
        let task = Task { [weak self, database, sessionID] in
            defer { self?.pendingWrite = nil }
            do {
                try await database.saveAddedStop(added, visit: visit, sessionID: sessionID)
                guard let self else { return }
                self.addedStops.append(added)
                self.stops = TripAddedStop.itinerary(planned: self.plannedStops, added: self.addedStops)
                if let visit { self.visits.append(visit) }
                // The stop BlackBox watches for may have changed.
                self.dwell = PlannedTripDwell()
                self.saveFailed = false
            } catch {
                self?.saveFailed = true
            }
        }
        pendingWrite = task
        await task.value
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

    /// The fix's own speed, or when it has none, the distance from the previous fix over the
    /// time between them.
    private func isDriving(_ fix: TripTraceFix, after previous: TripTraceFix?) -> Bool {
        if let speed = fix.speedMetresPerSecond, speed >= 0 { return speed >= Self.drivingSpeed }
        guard let previous else { return false }
        let seconds = fix.timestamp.timeIntervalSince(previous.timestamp)
        guard (1...30).contains(seconds) else { return false }
        let metres = distance(from: fix, latitude: previous.latitude, longitude: previous.longitude)
        return metres / seconds >= Self.drivingSpeed
    }

    private func stationarySpeed(_ fix: TripTraceFix) -> Double {
        guard let speed = fix.speedMetresPerSecond, (0...1).contains(speed) else { return -1 }
        return speed
    }

    /// Accurate to 40 m and at most 10 s old. Screens pass the time of their once-a-second
    /// refresh, which can be up to a second before a fix that has just arrived, so a fix a little
    /// ahead of `now` still counts as fresh.
    private func isReliable(_ fix: TripTraceFix, now: Date) -> Bool {
        (0...40).contains(fix.accuracyMetres) && (-2...10).contains(now.timeIntervalSince(fix.timestamp))
    }

    private func distance(from fix: TripTraceFix, latitude: Double, longitude: Double) -> Double {
        CLLocation(latitude: fix.latitude, longitude: fix.longitude)
            .distance(from: CLLocation(latitude: latitude, longitude: longitude))
    }
}

/// The first value given to `finish`; later ones are ignored. Everything runs on the main
/// actor, so no locking is needed.
@MainActor
private final class FirstResult<Value: Sendable> {
    private var continuation: CheckedContinuation<Value?, Never>?
    private var result: Value??

    func finish(_ value: Value?) {
        guard result == nil else { return }
        result = .some(value)
        continuation?.resume(returning: value)
        continuation = nil
    }

    func value() async -> Value? {
        if let result { return result }
        return await withCheckedContinuation { continuation = $0 }
    }
}
