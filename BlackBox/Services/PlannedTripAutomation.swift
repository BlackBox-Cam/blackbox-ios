import CoreLocation
import Foundation
import Observation
import UIKit

/// Region events wake verification. Raw boundary crossings never start or stop a drive.
@MainActor
@Observable
final class PlannedTripAutomation {
    private enum Target {
        case start(PlannedTrip)
        case arrival(PlannedTrip, sessionID: String, startedAt: Date)

        var id: String {
            switch self {
            case .start(let plan): "start" + plan.id.filter { $0.isLetter || $0.isNumber }
            case .arrival(_, let id, _): "arrival" + id.filter { $0.isLetter || $0.isNumber }
            }
        }

        var endpoint: PlannedTrip.Endpoint {
            switch self {
            case .start(let plan): plan.start
            case .arrival(let plan, _, _): plan.end
            }
        }
    }

    private(set) var stopTracker: TripStopTracker?
    private(set) var pendingVideoPlan: PlannedTrip?
    private let database: DatabaseManagerProtocol
    private let tracking: TrackingTripController
    private let trips: TripController
    private var target: Target?
    private var monitor: CLMonitor?
    @ObservationIgnored private var openingMonitor: Task<CLMonitor, Never>?
    private var hasLeftDestination = false
    private var stopAtArrival: (@MainActor () async -> Void)?
    @ObservationIgnored private var eventTask: Task<Void, Never>?
    @ObservationIgnored private var verificationTask: Task<Void, Never>?
    @ObservationIgnored private var timeoutTask: Task<Void, Never>?
    @ObservationIgnored private var backgroundSession: CLBackgroundActivitySession?
    @ObservationIgnored private var configurationRevision = 0
    @ObservationIgnored private var verificationRevision = 0

    init(database: DatabaseManagerProtocol, tracking: TrackingTripController, trips: TripController) {
        self.database = database
        self.tracking = tracking
        self.trips = trips
    }

    isolated deinit {
        openingMonitor?.cancel()
        eventTask?.cancel()
        verificationTask?.cancel()
        timeoutTask?.cancel()
        backgroundSession?.invalidate()
    }

    func restore() async {
        if case .arrival = target { return }
        let revision = configurationRevision
        guard let plan = try? await database.fetchArmedPlan(), revision == configurationRevision else {
            if revision == configurationRevision { await configure(nil) }
            return
        }
        await configure(plan.automatic == true ? .start(plan) : nil)
    }

    func didStart(
        planID: String, sessionID: String, startedAt: Date,
        isActive: @MainActor () -> Bool, stop: @escaping @MainActor () async -> Void
    ) async {
        let plan = try? await database.fetchPlan(sessionID: sessionID)
        guard isActive() else { return }
        guard let plan, plan.id == planID else { return }
        if !plan.stops.isEmpty {
            stopTracker = TripStopTracker(sessionID: sessionID, stops: plan.stops, database: database)
        }
        guard plan.automatic == true else { return }
        stopAtArrival = stop
        hasLeftDestination = false
        await configure(.arrival(plan, sessionID: sessionID, startedAt: startedAt))
    }

    func receiveStopFix(_ fix: TripTraceFix, sessionID: String) async {
        guard let stopTracker, stopTracker.sessionID == sessionID else { return }
        await stopTracker.receive(fix)
    }

    func didStop(sessionID: String, at date: Date) async {
        if let stopTracker, stopTracker.sessionID == sessionID {
            await stopTracker.finish(at: date)
            if self.stopTracker === stopTracker { self.stopTracker = nil }
        }
        guard case .arrival(_, let activeID, _) = target, activeID == sessionID else { return }
        stopAtArrival = nil
        await configure(nil)
        await restore()
    }

    func takeVideoRequest() async -> PlannedTrip? {
        guard let plan = pendingVideoPlan else { return nil }
        pendingVideoPlan = nil
        guard !trips.hasActiveTrip else { return nil }
        if UIApplication.shared.applicationState == .active { return plan }
        if tracking.authorizationStatus == .authorizedAlways {
            tracking.prepareNewDrive()
            await tracking.startIfAuthorized(planID: plan.id, reason: .automatic)
        }
        return nil
    }

    private func configure(_ next: Target?) async {
        configurationRevision += 1
        let revision = configurationRevision
        let oldID = target?.id
        target = next
        if oldID != next?.id { stopVerification() }

        if monitor == nil {
            if openingMonitor == nil {
                openingMonitor = Task { await CLMonitor("BlackBoxPlannedTrip") }
            }
            guard let opened = await openingMonitor?.value else { return }
            if monitor == nil {
                monitor = opened
                eventTask = Task { [weak self] in
                    do {
                        for try await event in await opened.events {
                            guard !Task.isCancelled, let self else { return }
                            self.receive(event)
                        }
                    } catch {}
                }
            }
            openingMonitor = nil
        }
        guard let monitor, revision == configurationRevision else {
            if let monitor { await reconcile(monitor) }
            return
        }
        await reconcile(monitor)
    }

    private func reconcile(_ monitor: CLMonitor) async {
        let revision = configurationRevision
        let expected = target
        let identifiers = await monitor.identifiers
        guard revision == configurationRevision else { return }
        for id in identifiers where id != expected?.id {
            await monitor.remove(id)
            guard revision == configurationRevision else { return }
        }
        guard let expected else { return }
        if !identifiers.contains(expected.id) {
            let endpoint = expected.endpoint
            let condition = CLMonitor.CircularGeographicCondition(
                center: CLLocationCoordinate2D(latitude: endpoint.latitude, longitude: endpoint.longitude),
                radius: PlannedTripDwell.radius
            )
            await monitor.add(condition, identifier: expected.id)
        }
        guard revision == configurationRevision else { return }
        if let record = await monitor.record(for: expected.id), revision == configurationRevision {
            receive(record.lastEvent)
        }
    }

    private func receive(_ event: CLMonitor.Event) {
        guard let target, target.id == event.identifier else { return }
        switch event.state {
        case .unsatisfied:
            stopVerification()
            if case .arrival = target { hasLeftDestination = true }
        case .satisfied:
            if case .arrival = target, !hasLeftDestination { return }
            startVerification(target)
        default:
            stopVerification()
        }
    }

    private func startVerification(_ target: Target) {
        guard verificationTask == nil else { return }
        if case .start = target, trips.hasActiveTrip { return }
        if UIApplication.shared.applicationState != .active {
            guard tracking.authorizationStatus == .authorizedAlways else { return }
            backgroundSession = CLBackgroundActivitySession()
        }
        verificationRevision += 1
        let revision = verificationRevision
        verificationTask = Task { [weak self] in
            var dwell = PlannedTripDwell()
            let goal = target.endpoint
            let destination = CLLocation(latitude: goal.latitude, longitude: goal.longitude)
            do {
                for try await update in CLLocationUpdate.liveUpdates(.automotiveNavigation) {
                    guard !Task.isCancelled, let self, self.target?.id == target.id,
                          self.verificationRevision == revision else { return }
                    if update.authorizationDenied || update.authorizationDeniedGlobally { break }
                    guard let fix = update.location else { continue }
                    let arrival: Bool
                    if case .arrival(_, _, let startedAt) = target {
                        arrival = true
                        guard fix.timestamp.timeIntervalSince(startedAt) >= 30 else { continue }
                    } else {
                        arrival = false
                    }
                    if dwell.accepts(
                        distance: fix.distance(from: destination), accuracy: fix.horizontalAccuracy,
                        speed: fix.speed, fixTime: fix.timestamp, now: .now, clock: .now, arrival: arrival
                    ) {
                        await self.transition(target)
                        return
                    }
                }
            } catch {}
            if let self, self.verificationRevision == revision { self.stopVerification() }
        }
        if case .start = target {
            timeoutTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(45))
                if !Task.isCancelled, let self, self.verificationRevision == revision { self.stopVerification() }
            }
        }
    }

    private func stopVerification() {
        verificationRevision += 1
        verificationTask?.cancel()
        verificationTask = nil
        timeoutTask?.cancel()
        timeoutTask = nil
        backgroundSession?.invalidate()
        backgroundSession = nil
    }

    private func transition(_ target: Target) async {
        // Do not cancel the task while it is handing off to the shared trip controller.
        verificationTask = nil
        timeoutTask?.cancel()
        timeoutTask = nil
        defer {
            backgroundSession?.invalidate()
            backgroundSession = nil
        }
        guard self.target?.id == target.id else { return }

        switch target {
        case .start(let plan):
            guard !trips.hasActiveTrip, pendingVideoPlan == nil else { return }
            if plan.requestedMode == .video, UIApplication.shared.applicationState == .active {
                pendingVideoPlan = plan
            } else {
                tracking.prepareNewDrive()
                await tracking.startIfAuthorized(planID: plan.id, reason: .automatic)
            }
        case .arrival:
            await stopAtArrival?()
        }
    }
}
