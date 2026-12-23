import CoreLocation
import Foundation
import Observation
import OSLog

/// Owns GPS-only recording independently of the screen displaying it.
@MainActor
@Observable
final class TrackingTripController {
    enum State: Equatable {
        case idle
        case awaitingPermission
        case starting
        case recording
        case paused
        case stopping
        case saveFailed
        case completed(String)
        case startFailed
    }

    private(set) var startFailureMessage: String?
    private(set) var isRecoveredPause = false
    private(set) var state: State = .idle
    private(set) var elapsedSeconds = 0
    private(set) var gpsStatus: GPSStatus = .notSetUp
    private(set) var speedKmh: Double?
    /// The plan this trip follows, if any: its destination fills the screen's "To …" card.
    private(set) var plan: PlannedTrip?
    /// Manual or automatic, and when: an automatic start shows a banner on the trip screen.
    private(set) var startReason: TripStartReason = .manual
    private(set) var startedAt: Date?
    /// The distance driven, kept after Stop so "Saving trip…" can still show it.
    private(set) var endedDistance: String?
    private var trace: TripTraceRecorder?
    @ObservationIgnored weak var automation: PlannedTripAutomation?

    private let trips: TripController
    private let database: DatabaseManagerProtocol
    private let location: LocationServiceProtocol
    private let speed: SpeedServiceProtocol
    private let settings: AppSettings
    private let logger = Logger(subsystem: "blackbox", category: "tracking")

    @ObservationIgnored private var updateTask: Task<Void, Never>?
    @ObservationIgnored private var sessionID: String?
    @ObservationIgnored private var unsavedSession: Session?
    @ObservationIgnored private var activeSpan: ContinuousClock.Instant?
    @ObservationIgnored private var activeDuration: Duration = .zero
    @ObservationIgnored private var spanStartedAt: Date?
    @ObservationIgnored private var lastPauseAt: Date?
    @ObservationIgnored private var lastSpeedTimestamp: Date?
    @ObservationIgnored private var lastSavedFix: Date?
    @ObservationIgnored private var attemptedFirstCheckpoint = false
    @ObservationIgnored private var nextCheckpoint: ContinuousClock.Instant?
    @ObservationIgnored private var recoveredTopSpeed = 0.0
    @ObservationIgnored private var movingSpeedSum = 0.0
    @ObservationIgnored private var movingSpeedCount = 0

    init(
        trips: TripController,
        database: DatabaseManagerProtocol,
        location: LocationServiceProtocol,
        speed: SpeedServiceProtocol,
        settings: AppSettings
    ) {
        self.trips = trips
        self.database = database
        self.location = location
        self.speed = speed
        self.settings = settings
    }

    isolated deinit {
        updateTask?.cancel()
    }

    var attachmentSessionID: String? { state == .recording ? sessionID : nil }

    private(set) var attachmentFixesAtStop: [TripTraceFix] = []
    var attachmentFixes: [TripTraceFix] {
        if let trace { return Array((trace.displayFixes ?? []).suffix(64)) }
        return attachmentFixesAtStop
    }

    var authorizationStatus: CLAuthorizationStatus { location.authorizationStatus }
    var displayFixes: [TripTraceFix] { trace?.displayFixes ?? [] }
    var formattedSpeed: String { speedKmh.map { settings.formatSpeed($0) } ?? "Unavailable" }
    var formattedDistance: String {
        if let endedDistance, trace == nil { return endedDistance }
        return DisplayFormatting.distance(trace?.distance ?? .unavailable)
    }
    /// Speed as a bare number for the 76pt figure, with the unit separate.
    /// Current speed without its unit; `nil` until GPS reports one.
    var speedValue: String? { speedKmh.map { settings.formatSpeedValue($0) } }
    var speedUnitLabel: String { settings.speedUnitLabel }
    var formattedTopSpeed: String { settings.formatSpeedValue(max(recoveredTopSpeed, speed.topSpeedKmh)) }
    /// Distance driven so far, for figures that split number and unit. `nil` while unmeasured.
    var drivenMetres: Double? {
        guard let driven = trace?.distance, driven.coverage != .unavailable else { return nil }
        return driven.metres
    }
    /// Planned route distance less the distance driven so far, as the design shows it
    /// ("2.4 km left"). `nil` without a route preview or a measured distance.
    var remainingMetres: Double? {
        guard let planned = plan?.route?.distanceMetres,
              let driven = trace?.distance, driven.coverage != .unavailable else { return nil }
        return max(0, planned - driven.metres)
    }
    var formattedDuration: String {
        DisplayFormatting.sessionDuration(seconds: Double(elapsedSeconds), style: .paddedHours)
    }

    var ownsDrive: Bool {
        switch state {
        case .starting, .recording, .paused, .stopping, .saveFailed: true
        default: false
        }
    }

    var stopTracker: TripStopTracker? { automation?.stopTracker }

    /// The tracker to add a stop to, made for this trip if it has none. Only while recording.
    func stopTrackerForAdding() -> TripStopTracker? {
        guard state == .recording || state == .paused, let sessionID else { return nil }
        return automation?.stopTracker(forAddingTo: sessionID)
    }

    func restorePausedTrip(_ trip: RecoveredStopTrip) {
        guard state == .idle else { return }
        let session = trip.session
        sessionID = session.id
        startedAt = session.startTime
        startReason = session.startReason ?? .manual
        plan = trip.plan
        activeDuration = .seconds(session.activeDurationSeconds ?? 0)
        elapsedSeconds = Int(durationSeconds)
        lastPauseAt = session.lastRecordedAt
        speed.reset()
        recoveredTopSpeed = session.topSpeedKmh
        for batch in trip.batches {
            for fix in batch.fixes {
                guard let speed = fix.speedMetresPerSecond.map({ $0 * 3.6 }), speed.isFinite else { continue }
                recoveredTopSpeed = max(speed, recoveredTopSpeed)
                if speed >= 2 {
                    movingSpeedSum += speed
                    movingSpeedCount += 1
                }
            }
        }
        trace = TripTraceRecorder(recovering: trip, database: database, showsLiveRoute: true)
        isRecoveredPause = true
        state = .paused
    }

    func resumeRecoveredTrip() async {
        guard isRecoveredPause, state == .paused, let sessionID, let startedAt else { return }
        let status = GPSStatus.permission(authorizationStatus)
        gpsStatus = status
        guard status == .ready else {
            if status == .notSetUp { location.requestPermission() }
            return
        }
        trace?.start(updates: location.traceLocations()) { [weak automation] fix in
            await automation?.receiveStopFix(fix, sessionID: sessionID)
        }
        location.startUpdating()
        isRecoveredPause = false
        await togglePause()
        guard state == .recording else { return }
        startUpdates()
        if let plan {
            await automation?.didStart(
                planID: plan.id, sessionID: sessionID, startedAt: startedAt,
                isActive: { [weak self] in self?.state == .recording && self?.sessionID == sessionID },
                stop: { [weak self] in await self?.stop(reason: .arrival) }
            )
        }
    }

    func prepareNewDrive() {
        if case .completed = state { state = .idle }
        if case .startFailed = state { state = .idle }
    }

    func startIfAuthorized(planID: String? = nil, reason: TripStartReason = .manual) async {
        guard state == .idle || state == .awaitingPermission else { return }

        let permission = GPSStatus.permission(authorizationStatus)
        gpsStatus = permission
        switch permission {
        case .notSetUp:
            if state == .idle {
                state = .awaitingPermission
                location.requestPermission()
            }
            return
        case .off, .searching:
            state = .awaitingPermission
            return
        case .ready:
            break
        }

        startFailureMessage = nil
        state = .starting
        do {
            guard let session = try await trips.begin(mode: .noMedia, reason: reason, planID: planID) else {
                state = .startFailed
                return
            }
            if GPSStatus.permission(authorizationStatus) != .ready {
                try await trips.discardUnstartedTrip(id: session.id)
                state = .idle
                return
            }
            sessionID = session.id
            self.startReason = reason
            startedAt = session.startTime
            endedDistance = nil
            plan = nil
            recoveredTopSpeed = 0
            speed.reset()
            elapsedSeconds = 0
            speedKmh = nil
            activeDuration = .zero
            lastPauseAt = nil
            lastSpeedTimestamp = nil
            lastSavedFix = nil
            attemptedFirstCheckpoint = false
            movingSpeedSum = 0
            movingSpeedCount = 0
            beginSpan(at: session.startTime)

            let recorder = TripTraceRecorder(sessionID: session.id, startedAt: session.startTime, database: database, showsLiveRoute: true)
            trace = recorder
            recorder.start(updates: location.traceLocations()) { [weak automation] fix in
                await automation?.receiveStopFix(fix, sessionID: session.id)
            }
            location.startUpdating()
            trips.activate(id: session.id)
            state = .recording
            startUpdates()
            if let planID {
                plan = try? await database.fetchPlan(sessionID: session.id)
                await automation?.didStart(
                    planID: planID, sessionID: session.id, startedAt: session.startTime,
                    isActive: { [weak self] in
                        guard let self, self.sessionID == session.id else { return false }
                        return self.state == .recording || self.state == .paused
                    },
                    stop: { [weak self] in await self?.stop(reason: .arrival) }
                )
            }
        } catch let error as TripController.StartError {
            startFailureMessage = error.localizedDescription
            state = .startFailed
        } catch {
            logger.error("Could not start the GPS-only drive.")
            state = .startFailed
        }
    }

    func togglePause() async {
        guard let sessionID else { return }
        let at = Date.now
        let paused: Bool
        switch state {
        case .recording:
            closeSpan()
            lastPauseAt = at
            trace?.pause(at: at)
            speedKmh = nil
            state = .paused
            paused = true
        case .paused:
            beginSpan(at: at)
            trace?.resume(at: at)
            state = .recording
            paused = false
        default:
            return
        }
        do {
            try await trips.setPaused(paused, id: sessionID, activeDuration: durationSeconds, recordedAt: at)
        } catch {
            logger.error("Could not persist the GPS-only drive's pause state.")
        }
    }

    func stop(reason: TripStopReason = .manual) async {
        guard let sessionID, let session = trips.claimStop(id: sessionID) else { return }
        let stoppedAt = Date.now
        let wasRecording = state == .recording
        let finalFix = wasRecording ? usableFix(at: stoppedAt) : nil
        if let finalFix { updateSpeed(from: finalFix) }

        attachmentFixesAtStop = attachmentFixes
        state = .stopping
        isRecoveredPause = false
        speedKmh = nil
        closeSpan()
        trace?.pause(at: stoppedAt)
        await automation?.willStop(sessionID: sessionID)
        updateTask?.cancel()
        location.stopUpdating()
        await updateTask?.value
        updateTask = nil
        if let finalFix { await saveCheckpoint(for: finalFix, sessionID: sessionID) }
        let route = await trace?.finish()
        endedDistance = route.map { DisplayFormatting.distance($0.distance) }
        trace = nil

        var completed = session
        completed.status = "completed"
        completed.stopReason = reason
        completed.endTime = max(stoppedAt, session.startTime)
        completed.lastRecordedAt = wasRecording ? stoppedAt : lastPauseAt
        completed.activeDurationSeconds = durationSeconds
        completed.traceIncomplete = route?.incomplete
        completed.totalDistanceMetres = route?.distance.metres ?? 0
        completed.distanceCoverage = route?.distance.coverage ?? .unavailable
        completed.topSpeedKmh = max(recoveredTopSpeed, speed.topSpeedKmh)
        completed.averageSpeedKmh = movingSpeedCount == 0 ? 0 : movingSpeedSum / Double(movingSpeedCount)
        speed.reset()
        unsavedSession = completed
        await saveCompletion()
    }

    func retrySave() async {
        guard state == .saveFailed else { return }
        state = .stopping
        await saveCompletion()
    }

    private func saveCompletion() async {
        guard let completed = unsavedSession else { return }
        do {
            try await trips.finish(completed)
            await automation?.didStop(sessionID: completed.id)
            if completed.stopReason == .arrival { await automation?.deliverScheduleEvents() }
            unsavedSession = nil
            sessionID = nil
            state = .completed(completed.id)
        } catch {
            logger.error("Could not finalize the GPS-only drive.")
            state = .saveFailed
        }
    }

    private var durationSeconds: TimeInterval {
        let span = activeSpan.map { $0.duration(to: .now) } ?? .zero
        let components = (activeDuration + span).components
        return Double(components.seconds) + Double(components.attoseconds) / 1e18
    }

    private func beginSpan(at date: Date) {
        let now = ContinuousClock.now
        activeSpan = now
        nextCheckpoint = now
        spanStartedAt = date
    }

    private func closeSpan() {
        if let activeSpan { activeDuration += activeSpan.duration(to: .now) }
        activeSpan = nil
        nextCheckpoint = nil
        elapsedSeconds = Int(durationSeconds)
    }

    private func startUpdates() {
        updateTask = Task { [weak self] in
            while !Task.isCancelled {
                guard self != nil else { return }
                await self?.tick()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func tick() async {
        let now = Date.now
        gpsStatus = GPSStatus.live(authorization: authorizationStatus, location: location.currentLocation, now: now)
        guard state == .recording, let sessionID else { return }

        elapsedSeconds = Int(durationSeconds)
        let fix = usableFix(at: now)
        if let fix {
            updateSpeed(from: fix)
        } else {
            speedKmh = nil
        }

        let checkpointDue = nextCheckpoint.map { $0 <= .now } ?? false
        if checkpointDue { nextCheckpoint = .now.advanced(by: .seconds(60)) }
        if let fix, checkpointDue || !attemptedFirstCheckpoint {
            attemptedFirstCheckpoint = true
            await saveCheckpoint(for: fix, sessionID: sessionID)
        }
        guard checkpointDue, !Task.isCancelled, state == .recording else { return }
        do {
            try await trips.checkpointProgress(
                id: sessionID, topSpeed: speed.topSpeedKmh, activeDuration: durationSeconds, recordedAt: .now
            )
        } catch {
            logger.error("Could not checkpoint GPS-only drive progress.")
        }
    }

    private func usableFix(at now: Date) -> CLLocation? {
        guard let fix = location.currentLocation, let spanStartedAt,
              fix.timestamp.timeIntervalSince(spanStartedAt) >= 0, now.timeIntervalSince(fix.timestamp) >= 0,
              GPSStatus.live(authorization: authorizationStatus, location: fix, now: now) == .ready,
              CLLocationCoordinate2DIsValid(fix.coordinate) else { return nil }
        return fix
    }

    private func updateSpeed(from fix: CLLocation) {
        guard fix.speed.isFinite, fix.speed >= 0 else {
            speedKmh = nil
            return
        }
        speedKmh = fix.speed * 3.6
        guard lastSpeedTimestamp.map({ fix.timestamp > $0 }) ?? true else { return }
        lastSpeedTimestamp = fix.timestamp
        speed.update(from: fix)
        if speed.currentSpeedKmh >= 2 {
            movingSpeedSum += speed.currentSpeedKmh
            movingSpeedCount += 1
        }
    }

    private func saveCheckpoint(for fix: CLLocation, sessionID: String) async {
        guard fix.speed.isFinite, fix.speed >= 0,
              lastSavedFix.map({ fix.timestamp > $0 }) ?? true else { return }
        let point = LocationPoint(
            sessionId: sessionID, latitude: fix.coordinate.latitude, longitude: fix.coordinate.longitude,
            altitudeMetres: fix.verticalAccuracy >= 0 ? fix.altitude : nil,
            speedKmh: fix.speed * 3.6, accuracyMetres: fix.horizontalAccuracy, timestamp: fix.timestamp
        )
        do {
            try await database.saveLocationPoint(point)
            lastSavedFix = fix.timestamp
        } catch {
            logger.error("Could not save a GPS-only drive checkpoint.")
        }
    }
}
