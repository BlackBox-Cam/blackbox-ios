import CoreLocation
import Foundation
import Observation
import UIKit

/// Region events wake verification. Raw boundary crossings never start or stop a drive.
///
/// An armed automatic trip starts when you drive off from its start (`PlannedTripDeparture`).
/// While the app is open, a continuous GPS feed watches for that; in the background, region
/// events wake a short GPS check. Arrival is checked on the trip's own GPS fixes as they're
/// recorded, so it doesn't depend on region events or on a location stream that pauses when
/// you park.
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

    private(set) var scheduleRevision = 0
    /// Changes whenever the armed target changes, so the app restarts `watchArmedStart()`.
    private(set) var armRevision = 0
    @ObservationIgnored private let scheduleFeed = ContinuousLocationFeed()
    @ObservationIgnored private let startFeed = ContinuousLocationFeed()
    @ObservationIgnored private var departure = PlannedTripDeparture()
    @ObservationIgnored private var arrivalDwell = PlannedTripDwell()
    @ObservationIgnored private var isTransitioning = false
    @ObservationIgnored private var scheduleFix: CLLocation?
    private let scheduleRegions = TripScheduleRegions()
    @ObservationIgnored private var scheduleWake: CLBackgroundActivitySession?
    @ObservationIgnored private var scheduleWakeTimeout: Task<Void, Never>?
    @ObservationIgnored private lazy var scheduleEvaluator = ScheduledTripEvaluator(database: database) { [weak self] in
        await self?.reconcileScheduleRegions()
    }
    private let scheduleReminders = TripScheduleReminders()
    private var offeredSchedule: (id: String, until: Date)?

    private(set) var stopTracker: TripStopTracker?
    /// The recording trip's latest position, so a tracker made for an added stop starts with it.
    @ObservationIgnored private var latestTripFix: (sessionID: String, fix: TripTraceFix)?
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
        scheduleWakeTimeout?.cancel()
        scheduleWake?.invalidate()
    }

    func restore() async {
        if case .arrival = target { return }
        if stopTracker != nil { return }
        let revision = configurationRevision
        guard let plan = try? await database.fetchArmedPlan(), revision == configurationRevision else {
            if revision == configurationRevision { await configure(nil) }
            return
        }
        await configure(plan.automatic == true ? .start(plan) : nil)
    }

    var canStartScheduledTrip: Bool { !trips.hasActiveTrip && pendingVideoPlan == nil }

    func schedulesChanged() { scheduleRevision += 1 }

    func reconcileScheduleRegions() async {
        guard let schedules = try? await database.fetchTripSchedules() else { return }
        await scheduleRegions.reconcile(schedules)
        if !Task.isCancelled { await scheduleReminders.reconcile(schedules) }
    }

    func watchScheduleRegions() async {
        await scheduleRegions.watch { [weak self] in
            guard let self else { return }
            if UIApplication.shared.applicationState != .active,
               self.tracking.authorizationStatus == .authorizedAlways {
                if self.scheduleWake == nil {
                    self.scheduleWake = CLBackgroundActivitySession()
                }
                self.scheduleWakeTimeout?.cancel()
                self.scheduleWakeTimeout = Task { [weak self] in
                    do { try await Task.sleep(for: .seconds(45)) } catch { return }
                    self?.scheduleWake?.invalidate()
                    self?.scheduleWake = nil
                }
            }
            await self.evaluateSchedules()
        }
    }

    func watchScheduleLocations() async {
        guard let schedules = try? await database.fetchTripSchedules(),
              schedules.contains(where: { $0.status == .scheduled || $0.status == .waitingForArrival }) else { return }
        guard tracking.authorizationStatus == .authorizedWhenInUse || tracking.authorizationStatus == .authorizedAlways
        else { return }
        for await fix in scheduleFeed.locations() {
            guard !Task.isCancelled else { return }
            scheduleFix = fix
            await evaluateSchedules()
        }
    }

    /// While the app is open with an armed automatic trip, watches GPS for you driving off from
    /// its start.
    func watchArmedStart() async {
        guard case .start(let plan) = target, UIApplication.shared.applicationState == .active,
              tracking.authorizationStatus == .authorizedWhenInUse || tracking.authorizationStatus == .authorizedAlways
        else { return }
        let armed = Target.start(plan)
        let start = CLLocation(latitude: plan.start.latitude, longitude: plan.start.longitude)
        for await fix in startFeed.locations() {
            guard !Task.isCancelled, target?.id == armed.id else { return }
            guard UIApplication.shared.applicationState == .active else { continue }
            if departure.accepts(distance: fix.distance(from: start), accuracy: fix.horizontalAccuracy,
                                 fixTime: fix.timestamp, now: .now) {
                await transition(armed)
                return
            }
        }
    }

    func watchScheduleTimes() async {
        await deliverScheduleEvents()
        guard let schedules = try? await database.fetchTripSchedules(),
              schedules.contains(where: { $0.status == .scheduled || $0.status == .waitingForArrival }) else { return }
        while !Task.isCancelled {
            await evaluateSchedules()
            await deliverScheduleEvents()
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
        }
    }

    private func evaluateSchedules() async {
        await scheduleEvaluator.evaluate(fix: scheduleFix) { [weak self] plan in
            guard let self, !self.trips.hasActiveTrip else { return false }
            if self.pendingVideoPlan != nil { return true }
            if let offer = self.offeredSchedule, offer.id == plan.id, offer.until > .now { return true }
            if plan.requestedMode == .video, UIApplication.shared.applicationState == .active {
                self.offeredSchedule = (plan.id, .now.addingTimeInterval(20))
                self.pendingVideoPlan = plan
                return true
            }
            guard self.tracking.authorizationStatus == .authorizedAlways ||
                    UIApplication.shared.applicationState == .active else { return false }
            self.tracking.prepareNewDrive()
            await self.tracking.startIfAuthorized(planID: plan.id, reason: .automatic)
            return self.trips.hasActiveTrip
        }
    }

    func didStart(
        planID: String, sessionID: String, startedAt: Date,
        isActive: @MainActor () -> Bool, stop: @escaping @MainActor () async -> Void
    ) async {
        let plan = try? await database.fetchPlan(sessionID: sessionID)
        guard isActive() else { return }
        guard let plan, plan.id == planID else { return }
        if let scheduleID = try? await database.activateTripSchedule(sessionID: sessionID, at: .now) {
            scheduleReminders.cancel(scheduleID: scheduleID)
            schedulesChanged()
            await deliverScheduleEvents()
        }
        guard isActive() else { return }
        if let stopTracker, stopTracker.sessionID == sessionID {
            stopTracker.adoptPlannedStops(plan.stops)
        } else if !plan.stops.isEmpty {
            stopTracker = TripStopTracker(sessionID: sessionID, stops: plan.stops, database: database)
        }
        guard plan.automatic == true else { return }
        stopAtArrival = stop
        hasLeftDestination = false
        arrivalDwell = PlannedTripDwell()
        await configure(.arrival(plan, sessionID: sessionID, startedAt: startedAt))
    }

    func restoreStopTracker(_ trip: RecoveredStopTrip) {
        stopTracker = TripStopTracker(
            sessionID: trip.session.id, stops: trip.plan.stops, database: database, visits: trip.visits,
            added: trip.addedStops
        )
    }

    /// The tracker for a trip that is recording, made on the first stop added during a trip
    /// that had no planned stops.
    func stopTracker(forAddingTo sessionID: String) -> TripStopTracker {
        if let stopTracker, stopTracker.sessionID == sessionID { return stopTracker }
        let tracker = TripStopTracker(sessionID: sessionID, stops: [], database: database)
        if let latestTripFix, latestTripFix.sessionID == sessionID { tracker.seed(latestTripFix.fix) }
        stopTracker = tracker
        return tracker
    }

    func receiveStopFix(_ fix: TripTraceFix, sessionID: String) async {
        latestTripFix = (sessionID, fix)
        if let stopTracker, stopTracker.sessionID == sessionID {
            await stopTracker.receive(fix)
        }
        await checkArrival(fix, sessionID: sessionID)
    }

    /// Stops an automatic trip once you've left the destination area, come back, and stayed
    /// there for eight seconds at walking speed or slower.
    private func checkArrival(_ fix: TripTraceFix, sessionID: String) async {
        guard let target, case .arrival(let plan, let activeID, let startedAt) = target, activeID == sessionID,
              fix.timestamp.timeIntervalSince(startedAt) >= 30 else { return }
        let end = CLLocation(latitude: plan.end.latitude, longitude: plan.end.longitude)
        let distance = CLLocation(latitude: fix.latitude, longitude: fix.longitude).distance(from: end)
        if distance - fix.accuracyMetres > PlannedTripDwell.radius { hasLeftDestination = true }
        guard hasLeftDestination else { return }
        // A parked phone often reports no speed; the eight seconds inside the area still apply.
        if arrivalDwell.accepts(
            distance: distance, accuracy: fix.accuracyMetres, speed: fix.speedMetresPerSecond ?? 0,
            fixTime: fix.timestamp, now: .now, clock: .now, arrival: true
        ) {
            await transition(target)
        }
    }

    func deliverScheduleEvents() async {
        await scheduleReminders.deliverEvents(database: database)
    }

    func willStop(sessionID: String) async {
        if let stopTracker, stopTracker.sessionID == sessionID {
            await stopTracker.prepareToFinish()
        }
    }

    func didStop(sessionID: String) async {
        if latestTripFix?.sessionID == sessionID { latestTripFix = nil }
        let ownsStopTracker = stopTracker?.sessionID == sessionID
        if ownsStopTracker { stopTracker = nil }
        if case .arrival(_, let activeID, _) = target, activeID == sessionID {
            stopAtArrival = nil
            await configure(nil)
            await restore()
        } else if ownsStopTracker, target == nil {
            await restore()
        }
    }

    func takeVideoRequest() async -> PlannedTrip? {
        guard let plan = pendingVideoPlan else { return nil }
        pendingVideoPlan = nil
        guard !trips.hasActiveTrip else { return nil }
        if offeredSchedule?.id == plan.id {
            guard let fix = scheduleFix, (0...40).contains(fix.horizontalAccuracy),
                  (0...10).contains(Date.now.timeIntervalSince(fix.timestamp)),
                  fix.distance(from: CLLocation(latitude: plan.start.latitude, longitude: plan.start.longitude))
                    + fix.horizontalAccuracy <= PlannedTripDwell.radius else {
                offeredSchedule = nil
                return nil
            }
        }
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
        if oldID != next?.id {
            stopVerification()
            departure = PlannedTripDeparture()
            armRevision += 1
        }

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
            switch target {
            case .arrival: hasLeftDestination = true
            case .start: if departure.hasBeenInside { startVerification(target) }
            }
        case .satisfied:
            if case .start = target {
                // At the start: the trip begins once you drive off.
                departure.noteInside()
                stopVerification()
                return
            }
            if !hasLeftDestination { return }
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
                    if case .start = target {
                        if self.departure.accepts(distance: fix.distance(from: destination), accuracy: fix.horizontalAccuracy,
                                                  fixTime: fix.timestamp, now: .now) {
                            await self.transition(target)
                            return
                        }
                        continue
                    }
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
        // GPS checks in the foreground, in the background and on the trip can all finish at once.
        guard !isTransitioning else { return }
        isTransitioning = true
        defer { isTransitioning = false }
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
