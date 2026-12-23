internal import AVFoundation
import CoreLocation
import Foundation
import OSLog
import Observation
import Synchronization
import UIKit

@MainActor
@Observable
final class ActiveSessionViewModel {
    enum SessionState: Equatable {
        case idle
        case recording
        case paused
        case completed(Session)
    }

    private(set) var sessionState: SessionState = .idle
    private(set) var isMuted: Bool = false
    private(set) var currentSpeed: String = "0"
    private(set) var elapsedSeconds: Int = 0
    private(set) var completedSessionID: String?
    private(set) var bookmarkMessage: String?
    /// The time of the last moment saved, for the "Moment marked · 08:36:51" pill.
    private(set) var lastMarkedAt: Date?
    private(set) var isRecoveredPause = false
    private(set) var recoveryError: String?
    private(set) var saveError: String?
    private var pendingCompletion: Session?
    var needsSaveRetry: Bool { pendingCompletion != nil }
    @ObservationIgnored private var recoveredRecording: RecoveredStopTrip?
    private(set) var showsIncidentPilot = false
    @ObservationIgnored private var incidentPilot: IncidentPilot?
    @ObservationIgnored private var isCaptureInterrupted = false
    private(set) var isMarkingMoment = false
    @ObservationIgnored private var pendingBookmark: TripBookmark?
    private(set) var storageWarningState: StorageWarningState = .ok
    private(set) var isThermallyThrottled: Bool = false
    /// When the latest segment was saved; `nil` until the first one is.
    private(set) var lastSegmentSavedAt: Date?
    /// Recording was paused because storage ran out; the dialog offers to free up space.
    private(set) var isPausedForStorage = false
    private(set) var isFreeingSpace = false
    /// Freeing up space found nothing more it was allowed to delete.
    private(set) var couldNotFreeSpace = false

    private let cameraService: CameraServiceProtocol
    private let locationService: LocationServiceProtocol
    private let speedService: SpeedServiceProtocol
    private let thermalMonitor: ThermalMonitorProtocol
    private let audioSessionService: AudioSessionService
    private let storageService: StorageServiceProtocol
    private let database: DatabaseManagerProtocol
    private let tripController: TripController
    var stopTracker: TripStopTracker? { plannedAutomation?.stopTracker }

    /// The tracker to add a stop to, made for this trip if it has none. Only while recording.
    func stopTrackerForAdding() -> TripStopTracker? {
        guard sessionState == .recording || sessionState == .paused, !isStopping,
              let currentSessionID else { return nil }
        return plannedAutomation?.stopTracker(forAddingTo: currentSessionID)
    }

    private let plannedAutomation: PlannedTripAutomation?
    private let retainWhileRecording: (ActiveSessionViewModel?) -> Void
    private let activeVideoCodec: VideoCodec
    private let requestsAudio: Bool
    private(set) var recordsAudio = false
    private let appSettings: AppSettings

    @ObservationIgnored private let taskBag = TaskBag()
    @ObservationIgnored private var pauseTask: Task<Void, Never>?
    @ObservationIgnored private var resumeTask: Task<Void, Never>?
    @ObservationIgnored private var pendingRotation: Task<Void, Never>?
    @ObservationIgnored private var isStopping = false
    @ObservationIgnored private var pauseBoundaries: [Date] = []
    @ObservationIgnored private var resumedAt: Date?
    @ObservationIgnored private var recordingSpanStart: ContinuousClock.Instant?
    @ObservationIgnored private var recordedDuration: Duration = .zero
    @ObservationIgnored private var currentSessionID: String?
    @ObservationIgnored private var videoLocationOverlay: VideoLocationOverlay?
    private var traceRecorder: TripTraceRecorder?
    @ObservationIgnored private var sessionDirectories: SessionDirectories?
    @ObservationIgnored private var recordingBaseTimestamp: String?
    @ObservationIgnored private let idleTimerOwnerID = UUID()
    /// Observed: the bottom panel shows it as the segment number.
    private var chunkIndex: Int = 0
    @ObservationIgnored private var chunkStartTimes: [Int: Date] = [:]
    @ObservationIgnored private var chunkEndTimes: [Int: Date] = [:]
    /// Observed: the speed panel shows the actual resolution when quality is lowered.
    private var lastConfiguredResolution: String = ""
    @ObservationIgnored private var finalizedChunkURLs: [URL] = []
    @ObservationIgnored private var chunkRotationIntervalSeconds: Int = 5 * 60
    @ObservationIgnored private var userMuted: Bool = false
    @ObservationIgnored private var isSystemPressureWarningActive = false
    @ObservationIgnored private var lastKnownValidLocation: CLLocation?
    @ObservationIgnored private var lastProcessedLocationTimestamp: Date?
    @ObservationIgnored nonisolated(unsafe) private var didBecomeActiveObserver:
        NSObjectProtocol?
    @ObservationIgnored nonisolated(unsafe) private
        var willEnterForegroundObserver: NSObjectProtocol?
    @ObservationIgnored nonisolated(unsafe) private
        var willResignActiveObserver: NSObjectProtocol?
    @ObservationIgnored nonisolated(unsafe) private
        var captureInterruptedObserver: NSObjectProtocol?
    @ObservationIgnored nonisolated(unsafe) private
        var captureInterruptionEndedObserver: NSObjectProtocol?
    @ObservationIgnored nonisolated(unsafe) private
        var captureRuntimeErrorObserver: NSObjectProtocol?
    private let logger = Logger(subsystem: "blackbox", category: "recording")

    init(
        cameraService: CameraServiceProtocol,
        locationService: LocationServiceProtocol,
        speedService: SpeedServiceProtocol,
        thermalMonitor: ThermalMonitorProtocol,
        audioSessionService: AudioSessionService,
        storageService: StorageServiceProtocol,
        database: DatabaseManagerProtocol,
        tripController: TripController,
        plannedAutomation: PlannedTripAutomation? = nil,
        retainWhileRecording: @escaping (ActiveSessionViewModel?) -> Void = { _ in },
        activeVideoCodec: VideoCodec = .hevc,
        recordsAudio: Bool = true,
        appSettings: AppSettings
    ) {
        self.cameraService = cameraService
        self.locationService = locationService
        self.speedService = speedService
        self.thermalMonitor = thermalMonitor
        self.audioSessionService = audioSessionService
        self.storageService = storageService
        self.database = database
        self.tripController = tripController
        self.plannedAutomation = plannedAutomation
        self.retainWhileRecording = retainWhileRecording
        self.activeVideoCodec = activeVideoCodec
        self.requestsAudio = recordsAudio
        self.appSettings = appSettings
        self.userMuted = !recordsAudio
        self.isMuted = !recordsAudio

        self.audioSessionService.onInterruption = { [weak self] event in
            self?.handleAudioInterruption(event)
        }

        registerForLifecycleNotifications()
        registerForCaptureNotifications()
    }

    var captureSession: AVCaptureSession {
        cameraService.engine.captureSession
    }

    var captureEngine: CaptureEngine { cameraService.engine }
    var isSwitchingCamera: Bool { cameraService.isSwitchingCamera }
    var usesDualCamera: Bool { captureEngine.isDualCamera }

    func isFeedRecording(_ role: TripVideoRole, at date: Date) -> Bool {
        sessionState == .recording && captureEngine.isFeedRecording(role, at: date)
    }

    var cameraPosition: AVCaptureDevice.Position {
        cameraService.currentPosition
    }

    var availableZoomFactors: [CGFloat] {
        cameraService.availableZoomFactors
    }

    var currentZoomFactor: CGFloat {
        cameraService.currentZoomFactor
    }

    var formattedElapsedTime: String {
        // Avoid String(format:) per project rules.
        let hours = elapsedSeconds / 3600
        let minutes = (elapsedSeconds % 3600) / 60
        let seconds = elapsedSeconds % 60
        return "\(twoDigits(hours)):\(twoDigits(minutes)):\(twoDigits(seconds))"
    }

    var speedUnitLabel: String {
        appSettings.speedUnitLabel
    }

    /// "88": the drive's top speed so far, in the user's unit.
    var formattedTopSpeed: String {
        appSettings.formatSpeedValue(speedService.topSpeedKmh)
    }

    var formattedDistance: String {
        DisplayFormatting.distance(traceRecorder?.distance ?? .unavailable)
    }

    /// "720p" from the resolution recording is using now; `nil` before it starts.
    var currentResolutionLabel: String? {
        let parts = lastConfiguredResolution.split(separator: "x")
        guard parts.count == 2, let width = Int(parts[0]), let height = Int(parts[1]) else {
            return nil
        }
        return "\(min(width, height))p"
    }

    /// "Segment 5 · last saved 1 min ago"; before the first save, how often it saves.
    func segmentStatus(at now: Date) -> String {
        let segment = "Segment \((chunkIndex + 1).formatted(.number))"
        guard let lastSegmentSavedAt else {
            let minutes = max(chunkRotationIntervalSeconds / 60, 1)
            return "\(segment) · saves every \(minutes.formatted(.number)) min"
        }

        let minutesAgo = Int(now.timeIntervalSince(lastSegmentSavedAt) / 60)
        let ago = minutesAgo < 1 ? "just now" : "\(minutesAgo.formatted(.number)) min ago"
        return "\(segment) · last saved \(ago)"
    }

    /// GPS state for the HUD pill. Takes the time so the view can re-check a fix going stale.
    func gpsStatus(at now: Date) -> GPSStatus {
        GPSStatus.live(
            authorization: locationService.authorizationStatus,
            location: locationService.currentLocation,
            now: now
        )
    }

    var shouldShowThermalWarning: Bool {
        sessionState == .recording && thermalMonitor.shouldWarn
    }

    func setZoomFactor(_ factor: CGFloat) {
        cameraService.setZoomFactor(factor)
    }

    func formattedZoomFactor(_ factor: CGFloat) -> String {
        let displayFactor = Double(factor * cameraService.zoomDisplayMultiplier)
        let truncatedDisplayFactor = (displayFactor * 100).rounded(.down) / 100
        let formattedFactor =
            if abs(truncatedDisplayFactor.rounded() - truncatedDisplayFactor) < 0.0001 {
                truncatedDisplayFactor.formatted(
                    FloatingPointFormatStyle<Double>.number.precision(
                        .fractionLength(0)
                    )
                )
            } else if abs((truncatedDisplayFactor * 10).rounded() - (truncatedDisplayFactor * 10)) < 0.0001 {
                truncatedDisplayFactor.formatted(
                    FloatingPointFormatStyle<Double>.number.precision(
                        .fractionLength(1)
                    )
                )
            } else {
                truncatedDisplayFactor.formatted(
                    FloatingPointFormatStyle<Double>.number.precision(
                        .fractionLength(2)
                    )
                )
            }

        return "\(formattedFactor)×"
    }

    func restorePausedTrip(_ trip: RecoveredStopTrip) {
        let session = trip.session
        currentSessionID = session.id
        recordedDuration = .seconds(session.activeDurationSeconds ?? 0)
        elapsedSeconds = Int(recordedDuration.components.seconds)
        pauseBoundaries = [session.lastRecordedAt ?? session.startTime]
        finalizedChunkURLs = MediaPathResolver.resolveChunkURLs(for: trip.chunks)
        lastSegmentSavedAt = trip.chunks.map(\.endTime).max()
        traceRecorder = TripTraceRecorder(recovering: trip, database: database)
        recoveredRecording = trip
        isRecoveredPause = true
        sessionState = .paused
        retainWhileRecording(self)
    }

    func dismissRecoveryError() { recoveryError = nil }
    func dismissSaveError() { saveError = nil }

    func onAppear(planID: String? = nil, reason: TripStartReason = .manual) async -> String? {
        guard sessionState == .idle, !Task.isCancelled else { return nil }
        let session: Session
        do {
            guard let claimed = try await tripController.begin(reason: reason, planID: planID, usesDualCamera: usesDualCamera) else {
                return "This drive is no longer available or another drive is already recording."
            }
            session = claimed
            currentSessionID = session.id
            retainWhileRecording(self)
        } catch let error as TripController.StartError {
            return error.localizedDescription
        } catch {
            logger.error("Could not claim recording: \(String(describing: error), privacy: .public)")
            return "The drive could not be saved. Try starting it again."
        }

        do {
            try checkRecordingStartup()
            recordsAudio = try await cameraService.prepareForRecording(withAudio: requestsAudio)
            try checkRecordingStartup()
            userMuted = !recordsAudio
            updateMuteState()
        } catch {
            await discardUnstartedTrip(session.id)
            if error is CancellationError { return nil }
            return error.localizedDescription
        }

        locationService.requestPermission()
        locationService.startUpdating()
        if recordsAudio {
            await audioSessionService.activateForRecording()
        }
        thermalMonitor.startMonitoring()
        await syncThermalThrottleState(rotateChunkIfRecording: false)

        if await startRecording(session: session) {
            guard !Task.isCancelled, UIApplication.shared.applicationState != .background else {
                _ = await stopSession(reason: .interrupted)
                return nil
            }
            cameraService.start()
            startThermalMonitoringIfNeeded()
            await refreshStorageWarningState()
            if let planID {
                await plannedAutomation?.didStart(
                    planID: planID, sessionID: session.id, startedAt: session.startTime,
                    isActive: { [weak self] in self?.currentSessionID == session.id && self?.isStopping == false },
                    stop: { [weak self] in
                        guard let self else { return }
                        self.completedSessionID = await self.stopSession(reason: .arrival)
                    }
                )
            }
            return nil
        }

        locationService.stopUpdating()
        thermalMonitor.stopMonitoring()
        if recordsAudio {
            await audioSessionService.deactivate()
        }
        await discardUnstartedTrip(session.id)
        return Task.isCancelled ? nil : "The video recorder could not start. Try starting the drive again."
    }

    private func checkRecordingStartup() throws {
        try Task.checkCancellation()
        if UIApplication.shared.applicationState == .background {
            throw CancellationError()
        }
    }

    private func discardUnstartedTrip(_ id: String) async {
        currentSessionID = nil
        retainWhileRecording(nil)
        sessionDirectories = nil
        do {
            try await storageService.deleteSessionData(sessionId: id)
        } catch {
            logger.error("Failed to remove unstarted session media: \(String(describing: error), privacy: .public)")
        }
        do {
            try await tripController.discardUnstartedTrip(id: id)
        } catch {
            logger.error("Failed to remove unstarted session: \(String(describing: error), privacy: .public)")
        }
    }

    isolated deinit {
        incidentPilot?.stop()
        pauseTask?.cancel()
        resumeTask?.cancel()
        pendingRotation?.cancel()
        releaseIdleTimerIfOwned(reason: "view model deinit")
        if let didBecomeActiveObserver {
            NotificationCenter.default.removeObserver(didBecomeActiveObserver)
        }
        if let willEnterForegroundObserver {
            NotificationCenter.default.removeObserver(
                willEnterForegroundObserver
            )
        }
        if let willResignActiveObserver {
            NotificationCenter.default.removeObserver(willResignActiveObserver)
        }
        if let captureInterruptedObserver {
            NotificationCenter.default.removeObserver(
                captureInterruptedObserver
            )
        }
        if let captureInterruptionEndedObserver {
            NotificationCenter.default.removeObserver(
                captureInterruptionEndedObserver
            )
        }
        if let captureRuntimeErrorObserver {
            NotificationCenter.default.removeObserver(
                captureRuntimeErrorObserver
            )
        }
        closeRecordingSpan()
        taskBag.cancelAutoStopTask()
        taskBag.cancelChunkRotationTask()
        taskBag.cancelLocationLogTask()
        taskBag.cancelSpeedMonitoringTask()
        taskBag.cancelThermalMonitoringTask()
        clearSystemPressureWarningIfNeeded()
    }

    func markMoment() async {
        guard !isStopping, pendingCompletion == nil, !isMarkingMoment, let id = currentSessionID,
              sessionState == .recording || sessionState == .paused else { return }
        let timestamp = Date.now
        let fix = traceRecorder?.latestAcceptedFix
        let placement = TripAttachmentStore.capturePlacement(at: timestamp, fixes: fix.map { [$0] } ?? [])
        let bookmark = pendingBookmark ?? TripBookmark(
            id: UUID(), sessionID: id, timestamp: timestamp, origin: .recording,
            position: placement.map { .init(latitude: $0.latitude, longitude: $0.longitude) }
        )
        isMarkingMoment = true
        defer { isMarkingMoment = false }
        do {
            try await database.saveBookmark(bookmark)
            pendingBookmark = nil
            lastMarkedAt = bookmark.timestamp
            bookmarkMessage = "Moment marked"
        } catch {
            pendingBookmark = bookmark
            bookmarkMessage = "Couldn’t mark moment. Tap again to retry."
        }
    }

    func dismissBookmarkMessage() {
        bookmarkMessage = nil
        lastMarkedAt = nil
    }

    func toggleCamera() {
        guard !usesDualCamera else { return }
        cameraService.toggleCamera()
    }

    func toggleMute() {
        guard recordsAudio else { return }
        userMuted.toggle()
        updateMuteState()
    }

    private func updateMuteState() {
        guard isMuted != userMuted else { return }
        isMuted = userMuted
        captureEngine.setRecordingMuted(userMuted)
    }

    private func handleAudioInterruption(
        _ event: AudioSessionService.InterruptionEvent
    ) {
        guard recordsAudio, !isStopping, sessionState == .recording || sessionState == .paused else { return }
        switch event {
        case .began(let reason):
            if reason == .builtInMicMuted {
                isMuted = true
                captureEngine.setRecordingMuted(true)
            }
        case .ended(let shouldResume):
            updateMuteState()
            if shouldResume {
                Task { await audioSessionService.activateForRecording() }
            }
            syncIdleTimerForSessionState(reason: "audio interruption ended")
        }
    }

    func togglePause() {
        guard !isStopping, pendingCompletion == nil else { return }
        switch sessionState {
        case .recording:
            let pausedAt = Date.now
            sessionState = .paused
            stopIncidentPilot()
            pauseBoundaries.append(pausedAt)
            chunkEndTimes[chunkIndex] = pausedAt
            lastKnownValidLocation = nil
            setIdleTimerDisabled(false, reason: "pause recording")
            closeRecordingSpan()
            traceRecorder?.pause(at: pausedAt)
            taskBag.cancelChunkRotationTask()
            let captureEngine = cameraService.engine
            let finalizedChunk = AsyncStream<[FinalizedCameraChunk]>.makeStream()
            captureEngine.stopRecording { chunks in
                finalizedChunk.continuation.yield(chunks)
                finalizedChunk.continuation.finish()
            }
            let precedingResume = resumeTask
            pauseTask = Task { [weak self] in
                guard let self else { return }
                await precedingResume?.value
                guard !Task.isCancelled else { return }
                await self.saveRecordingPause(true, at: pausedAt)
                await self.pendingRotation?.value
                for await chunks in finalizedChunk.stream {
                    guard !Task.isCancelled else { break }
                    await self.persistFinalizedChunks(chunks)
                }
            }
        case .paused:
            guard resumeTask == nil else { return }
            resumeTask = Task { [weak self] in
                await self?.resumeRecording()
            }
        default:
            break
        }
    }

    private func resumeRecording() async {
        defer { resumeTask = nil }
        await pauseTask?.value
        await pendingRotation?.value
        pauseTask = nil
        guard !Task.isCancelled, !isStopping else { return }
        let recovered = recoveredRecording
        if recovered != nil { await refreshStorageWarningState() }
        guard !Task.isCancelled, !isStopping else { return }
        if case .critical = storageWarningState {
            isPausedForStorage = true
            return
        }

        if let recovered {
            do {
                try await prepareRecoveredRecording(recovered)
            } catch is CancellationError {
                if recordsAudio { await audioSessionService.deactivate() }
                return
            } catch {
                if recordsAudio { await audioSessionService.deactivate() }
                recoveryError = error.localizedDescription
                return
            }
        }

        let dimensions = await captureVideoDimensions()
        guard !Task.isCancelled, !isStopping else {
            if recovered != nil, recordsAudio { await audioSessionService.deactivate() }
            return
        }
        let nextChunkIndex = chunkIndex + 1
        let outputURL = makeChunkOutputURL(index: nextChunkIndex)
        videoLocationOverlay?.resume(at: .now)
        guard await startRecordingEngine(
            outputURL: outputURL, width: dimensions.width, height: dimensions.height
        ) else {
            logger.error("Failed to resume writing.")
            if recovered != nil {
                if recordsAudio { await audioSessionService.deactivate() }
                recoveryError = "The video recorder could not resume. You can still save the drive."
            }
            return
        }

        chunkIndex = nextChunkIndex
        let now = Date.now
        resumedAt = now
        chunkStartTimes[nextChunkIndex] = now
        lastConfiguredResolution = "\(dimensions.width)x\(dimensions.height)"
        updateMuteState()
        sessionState = .recording
        isPausedForStorage = false
        guard !isStopping else { return }
        traceRecorder?.resume(at: now)
        startIncidentPilotIfEligible()
        setIdleTimerDisabled(true, reason: "resume recording")
        startTimerIfNeeded()
        startChunkRotationIfNeeded()
        if let recovered {
            recoveredRecording = nil
            isRecoveredPause = false
            startRecoveredRecording(recovered)
        }
        await saveRecordingPause(false, at: now)
        if let recovered {
            await plannedAutomation?.didStart(
                planID: recovered.plan.id, sessionID: recovered.session.id, startedAt: recovered.session.startTime,
                isActive: { [weak self] in
                    self?.currentSessionID == recovered.session.id && self?.sessionState == .recording && self?.isStopping == false
                },
                stop: { [weak self] in
                    guard let self else { return }
                    self.completedSessionID = await self.stopSession(reason: .arrival)
                }
            )
        }
    }

    private func saveRecordingPause(_ paused: Bool, at date: Date) async {
        guard let id = currentSessionID else { return }
        do {
            try await tripController.setPaused(
                paused, id: id, activeDuration: activeDurationSeconds, recordedAt: date
            )
        } catch {
            logger.error("Failed to save recording status: \(String(describing: error), privacy: .public)")
        }
    }

    func stopSession() async -> String? {
        await stopSession(reason: .manual)
    }

    private func prepareRecoveredRecording(_ trip: RecoveredStopTrip) async throws {
        try checkRecordingStartup()
        recordsAudio = try await cameraService.prepareForRecording(withAudio: requestsAudio)
        try checkRecordingStartup()
        guard !isStopping else { throw CancellationError() }
        let directories = try await storageService.createSessionDirectories(sessionId: trip.session.id)
        try checkRecordingStartup()
        guard !isStopping else { throw CancellationError() }
        sessionDirectories = directories
        if recordsAudio { await audioSessionService.activateForRecording() }
        try checkRecordingStartup()
        guard !isStopping else { throw CancellationError() }
        recordingBaseTimestamp = "resume-\(UUID().uuidString)"
        userMuted = !recordsAudio
        cameraService.engine.setPreferredBackCameraRotation(UIDevice.current.orientation == .landscapeRight ? 180 : 0)
        let showsLocation = trip.session.videoLocationEnabled ?? true
        cameraService.engine.resetHUD(showsLocation: showsLocation)
        videoLocationOverlay = showsLocation ? VideoLocationOverlay(engine: cameraService.engine) : nil
    }

    private func startRecoveredRecording(_ trip: RecoveredStopTrip) {
        let sessionID = trip.session.id
        traceRecorder?.start(updates: locationService.traceLocations()) { [weak plannedAutomation] fix in
            await plannedAutomation?.receiveStopFix(fix, sessionID: sessionID)
        }
        locationService.requestPermission()
        locationService.startUpdating()
        cameraService.start()
        thermalMonitor.startMonitoring()
        startThermalMonitoringIfNeeded()
        startLocationLoggingIfNeeded()
        startSpeedMonitoringIfNeeded()
    }

    private func stopSession(reason: TripStopReason) async -> String? {
        guard !isStopping else { return nil }
        isStopping = true
        defer { isStopping = false }
        if let pendingCompletion { return await persistCompletedSession(pendingCompletion) }
        guard let id = currentSessionID, let session = tripController.claimStop(id: id) else { return nil }

        let stoppedAt = Date.now
        stopIncidentPilot()
        closeRecordingSpan()
        traceRecorder?.pause(at: stoppedAt)
        await plannedAutomation?.willStop(sessionID: session.id)
        taskBag.cancelAutoStopTask()
        taskBag.cancelChunkRotationTask()
        taskBag.cancelLocationLogTask()
        taskBag.cancelSpeedMonitoringTask()
        taskBag.cancelThermalMonitoringTask()
        clearSystemPressureWarningIfNeeded()
        thermalMonitor.stopMonitoring()

        await resumeTask?.value
        if sessionState == .recording {
            chunkEndTimes[chunkIndex] = stoppedAt
        }
        let outputs = await stopRecording()
        await pauseTask?.value
        await pendingRotation?.value
        pauseTask = nil

        await logCurrentLocation()

        cameraService.stop()
        let overlayIncomplete = cameraService.engine.videoOverlayIncomplete || session.videoOverlayIncomplete == true
        let videoLocationEnabled = videoLocationOverlay != nil || session.videoLocationEnabled == true
            || (recoveredRecording != nil && session.videoLocationEnabled == nil)
        videoLocationOverlay = nil
        cameraService.engine.resetHUD()
        locationService.stopUpdating()
        let traceResult = await traceRecorder?.finish()
        traceRecorder = nil

        if recordsAudio {
            await audioSessionService.deactivate()
        }

        setIdleTimerDisabled(false, reason: reason.rawValue)

        await persistFinalizedChunks(outputs)
        for output in outputs {
            logRecordingOutput(url: output.url, durationSeconds: max(elapsedSeconds, 1))
        }
        if !usesDualCamera { await validateFinalizedChunksIfNeeded(elapsedSeconds: elapsedSeconds) }

        var completed = session
        completed.endTime = max(session.startTime, stoppedAt)
        completed.status = "completed"
        completed.stopReason = reason
        completed.traceIncomplete = traceResult?.incomplete
        completed.videoOverlayIncomplete = overlayIncomplete
        completed.videoLocationEnabled = videoLocationEnabled
        completed.activeDurationSeconds = activeDurationSeconds
        completed.lastRecordedAt = sessionState == .paused ? pauseBoundaries.last : stoppedAt
        completed.topSpeedKmh = max(session.topSpeedKmh, speedService.topSpeedKmh)
        completed.averageSpeedKmh = await calculateAverageSpeed(sessionId: session.id)
        let distance = traceResult?.distance ?? .unavailable
        completed.totalDistanceMetres = distance.metres
        completed.distanceCoverage = distance.coverage
        completed.totalFileSizeBytes = finalizedChunkURLs.reduce(into: Int64(0)) { total, url in
            total += Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        pendingCompletion = completed
        return await persistCompletedSession(completed)
    }

    private func persistCompletedSession(_ completed: Session) async -> String? {
        do {
            try await tripController.finish(completed)
            if completed.stopReason == .arrival { await plannedAutomation?.deliverScheduleEvents() }
            if completed.usesDualCamera == true {
                let completedID = completed.id
                Task { [database, storageService, logger] in
                    do {
                        try await CombinedVideoRenderer.render(sessionID: completedID, database: database, storage: storageService)
                    } catch is CancellationError {
                        return
                    } catch {
                        logger.error("Combined view could not finish: \(error.localizedDescription, privacy: .public)")
                    }
                }
            }
        } catch {
            logger.error("Failed to finalize Session: \(String(describing: error), privacy: .public)")
            sessionState = .paused
            saveError = "The recording files are still on this phone. Try saving the drive again."
            return nil
        }
        pendingCompletion = nil
        saveError = nil
        sessionState = .completed(completed)
        await plannedAutomation?.didStop(sessionID: completed.id)

        currentSessionID = nil
        recoveredRecording = nil
        isRecoveredPause = false
        retainWhileRecording(nil)
        sessionDirectories = nil
        recordingBaseTimestamp = nil
        chunkIndex = 0
        chunkStartTimes.removeAll(keepingCapacity: false)
        chunkEndTimes.removeAll(keepingCapacity: false)
        pauseBoundaries.removeAll(keepingCapacity: false)
        resumedAt = nil
        recordedDuration = .zero
        lastConfiguredResolution = ""
        finalizedChunkURLs.removeAll(keepingCapacity: false)
        lastKnownValidLocation = nil
        lastProcessedLocationTimestamp = nil
        speedService.reset()
        currentSpeed = speedService.currentSpeedFormatted
        updateHUDSpeedText()
        isThermallyThrottled = false
        return completed.id
    }

    private func startRecording(session: Session) async -> Bool {
        guard !Task.isCancelled, UIApplication.shared.applicationState != .background else { return false }
        do {
            sessionDirectories =
                try await storageService.createSessionDirectories(
                    sessionId: session.id
                )
        } catch {
            logger.error(
                "Failed to create session directories: \(String(describing: error), privacy: .public)"
            )
        }

        chunkIndex = 0
        chunkStartTimes[chunkIndex] = .now
        lastSegmentSavedAt = nil
        isPausedForStorage = false
        couldNotFreeSpace = false
        recordingBaseTimestamp = Date.now
            .formatted(
                .iso8601.year().month().day().time(
                    includingFractionalSeconds: false
                )
            )
            .replacing(":", with: "-")

        cameraService.engine.setPreferredBackCameraRotation(UIDevice.current.orientation == .landscapeRight ? 180 : 0)
        let dimensions = await captureVideoDimensions()
        guard !Task.isCancelled, UIApplication.shared.applicationState != .background else { return false }
        lastConfiguredResolution = "\(dimensions.width)x\(dimensions.height)"
        let outputURL = makeChunkOutputURL(index: chunkIndex)

        let showsLocation = appSettings.showsLocationOnVideo
        cameraService.engine.resetHUD(showsLocation: showsLocation)
        guard await startRecordingEngine(
            outputURL: outputURL, width: dimensions.width, height: dimensions.height
        ) else {
            logger.error("Failed to start writing.")
            return false
        }

        videoLocationOverlay = showsLocation ? VideoLocationOverlay(engine: cameraService.engine) : nil

        tripController.activate(id: session.id)
        do {
            try await tripController.recordVideoLocationPreference(showsLocation, id: session.id)
        } catch {
            logger.error("Could not checkpoint video location preference.")
        }
        let traceRecorder = TripTraceRecorder(sessionID: session.id, startedAt: .now, database: database)
        self.traceRecorder = traceRecorder
        traceRecorder.start(updates: locationService.traceLocations()) { [weak plannedAutomation] fix in
            await plannedAutomation?.receiveStopFix(fix, sessionID: session.id)
        }
        sessionState = .recording
        setIdleTimerDisabled(true, reason: "start recording")
        completedSessionID = nil
        speedService.reset()
        currentSpeed = speedService.currentSpeedFormatted
        updateHUDSpeedText()
        startTimerIfNeeded()
        startChunkRotationIfNeeded()
        startLocationLoggingIfNeeded()
        startSpeedMonitoringIfNeeded()
        startIncidentPilotIfEligible()
        //
        //#if DEBUG
        //        taskBag.setAutoStopTask(Task { [weak self] in
        //            try? await Task.sleep(for: .seconds(60))
        //            guard let self, !Task.isCancelled else { return }
        //            _ = await self.stopSession()
        //        })
        //#endif
        return true
    }

    private func startIncidentPilotIfEligible() {
        guard IncidentPilot.isEnabled, sessionState == .recording, !isStopping, !isCaptureInterrupted,
              UIApplication.shared.applicationState == .active, let sessionID = currentSessionID else { return }
        let pilot = incidentPilot ?? IncidentPilot(database: database)
        incidentPilot = pilot
        showsIncidentPilot = pilot.start(
            sessionID: sessionID,
            location: { [weak self] in self?.locationService.currentLocation },
            traceFix: { [weak self] in self?.traceRecorder?.latestAcceptedFix }
        )
    }

    private func stopIncidentPilot() {
        incidentPilot?.stop()
        showsIncidentPilot = false
    }

    private func registerForLifecycleNotifications() {
        didBecomeActiveObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.startIncidentPilotIfEligible()
                self?.syncIdleTimerForSessionState(
                    reason: "app did become active"
                )
            }
        }

        willEnterForegroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.syncIdleTimerForSessionState(
                    reason: "app will enter foreground"
                )
            }
        }

        willResignActiveObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.logger.warning(
                    "App will resign active while session state is \(String(describing: self.sessionState), privacy: .public)"
                )
                self.stopIncidentPilot()
                self.syncIdleTimerForSessionState(
                    reason: "app will resign active"
                )
            }
        }
    }

    private func registerForCaptureNotifications() {
        let captureSession = cameraService.engine.captureSession

        captureInterruptedObserver = NotificationCenter.default.addObserver(
            forName: AVCaptureSession.wasInterruptedNotification,
            object: captureSession,
            queue: .main
        ) { [weak self] notification in
            let reason =
                Self.captureInterruptionReason(from: notification) ?? "unknown"
            let isSystemPressureInterruption =
                Self.captureInterruptionIsSystemPressure(notification)
            Task { @MainActor in
                guard let self else { return }
                self.logger.error(
                    "Capture session interrupted: \(reason, privacy: .public)"
                )
                if isSystemPressureInterruption {
                    self.thermalMonitor.beginSystemPressureWarning()
                    self.isSystemPressureWarningActive = true
                }
                self.isCaptureInterrupted = true
                self.stopIncidentPilot()
                self.syncIdleTimerForSessionState(
                    reason: "capture interrupted (\(reason))"
                )
            }
        }

        captureInterruptionEndedObserver = NotificationCenter.default
            .addObserver(
                forName: AVCaptureSession.interruptionEndedNotification,
                object: captureSession,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    self.logger.info("Capture session interruption ended")
                    self.clearSystemPressureWarningIfNeeded()
                    self.isCaptureInterrupted = false
                    self.startIncidentPilotIfEligible()
                    self.syncIdleTimerForSessionState(
                        reason: "capture interruption ended"
                    )
                }
            }

        captureRuntimeErrorObserver = NotificationCenter.default.addObserver(
            forName: AVCaptureSession.runtimeErrorNotification,
            object: captureSession,
            queue: .main
        ) { [weak self] notification in
            let message =
                Self.captureRuntimeErrorMessage(from: notification)
                ?? "unknown runtime error"
            Task { @MainActor in
                guard let self else { return }
                self.logger.error(
                    "Capture session runtime error: \(message, privacy: .public)"
                )
                self.stopIncidentPilot()
                self.syncIdleTimerForSessionState(
                    reason: "capture runtime error"
                )
            }
        }
    }

    private func syncIdleTimerForSessionState(reason: String) {
        let shouldDisableIdleTimer =
            switch sessionState {
            case .recording:
                true
            case .idle, .paused, .completed:
                false
            }

        setIdleTimerDisabled(shouldDisableIdleTimer, reason: reason)
    }

    private func setIdleTimerDisabled(_ isDisabled: Bool, reason: String) {
        if isDisabled {
            IdleTimerOwnership.currentOwnerID = idleTimerOwnerID
        } else if IdleTimerOwnership.currentOwnerID != idleTimerOwnerID {
            logger.info(
                "Skipped idle timer update because a newer recording owner now controls it — reason: \(reason, privacy: .public)"
            )
            return
        }

        let previousValue = UIApplication.shared.isIdleTimerDisabled
        UIApplication.shared.isIdleTimerDisabled = isDisabled
        if !isDisabled {
            IdleTimerOwnership.currentOwnerID = nil
        }

        if previousValue != isDisabled {
            logger.info(
                "Idle timer \(isDisabled ? "disabled" : "enabled", privacy: .public) — reason: \(reason, privacy: .public)"
            )
        }
    }

    private func releaseIdleTimerIfOwned(reason: String) {
        guard IdleTimerOwnership.currentOwnerID == idleTimerOwnerID else { return }
        let previousValue = UIApplication.shared.isIdleTimerDisabled
        UIApplication.shared.isIdleTimerDisabled = false
        IdleTimerOwnership.currentOwnerID = nil

        if previousValue {
            logger.info(
                "Idle timer enabled — reason: \(reason, privacy: .public)"
            )
        }
    }

    private func startRecordingEngine(outputURL: URL, width: Int, height: Int)
        async -> Bool
    {
        await withCheckedContinuation { continuation in
            cameraService.engine.startRecording(
                to: outputURL,
                width: width,
                height: height,
                useHEVC: activeVideoCodec == .hevc,
                recordingPreset: effectiveRecordingPreset,
                isMuted: isMuted
            ) { engine in
                continuation.resume(returning: engine)
            }
        }
    }

    private func stopRecording() async -> [FinalizedCameraChunk] {
        await withCheckedContinuation { continuation in
            cameraService.engine.stopRecording { outputURL in
                continuation.resume(returning: outputURL)
            }
        }
    }

    private func rotateChunk(width: Int, height: Int) async {
        guard sessionState == .recording, !isStopping, pendingRotation == nil else { return }
        guard let recordingBaseTimestamp else { return }

        let previousChunkIndex = chunkIndex
        let previousResolution = lastConfiguredResolution
        let nextChunkIndex = chunkIndex + 1
        let nextURL = makeChunkOutputURL(baseTimestamp: recordingBaseTimestamp, index: nextChunkIndex)
        let started = AsyncStream<Bool>.makeStream()
        let finalized = AsyncStream<[FinalizedCameraChunk]>.makeStream()
        cameraService.engine.rotateChunk(
            to: nextURL,
            width: width,
            height: height,
            useHEVC: activeVideoCodec == .hevc,
            recordingPreset: effectiveRecordingPreset,
            isMuted: isMuted,
            didStartNewChunk: { engine in
                started.continuation.yield(engine)
                started.continuation.finish()
            },
            didFinalizePreviousChunk: { url in
                finalized.continuation.yield(url)
                finalized.continuation.finish()
            }
        )
        // The pause request may arrive before the new writer's callback reaches the main actor.
        // Reserve the index up front so Pause closes the writer queued immediately before it.
        let rotatedAt = Date.now
        chunkIndex = nextChunkIndex
        let rotation = Task { [weak self] in
            guard let self else { return }
            defer { self.pendingRotation = nil }
            for await didStart in started.stream {
                guard !Task.isCancelled else { return }
                if didStart {
                    if self.sessionState == .recording { self.captureEngine.setRecordingMuted(self.isMuted) }
                    self.chunkStartTimes[nextChunkIndex] = rotatedAt
                    self.chunkEndTimes[previousChunkIndex] = rotatedAt
                    self.lastConfiguredResolution = "\(width)x\(height)"
                } else {
                    self.chunkIndex = previousChunkIndex
                    self.chunkEndTimes[previousChunkIndex] = self.chunkEndTimes.removeValue(forKey: nextChunkIndex)
                }
            }
            for await chunks in finalized.stream {
                guard !Task.isCancelled else { break }
                await self.persistFinalizedChunks(chunks, resolution: previousResolution)
                if !self.usesDualCamera {
                    for chunk in chunks { await self.validateChunkDurationIfNeeded(url: chunk.url) }
                }
            }
        }
        pendingRotation = rotation
        await rotation.value
    }

    private func validateChunkDurationIfNeeded(url: URL) async {
        #if DEBUG
            let asset = AVURLAsset(url: url)
            let duration: CMTime
            do {
                duration = try await asset.load(.duration)
            } catch {
                logger.info(
                    "Chunk finalized (duration unavailable): \(url.lastPathComponent, privacy: .public)"
                )
                return
            }

            let seconds = duration.seconds
            let expected = Double(chunkRotationIntervalSeconds)
            let tolerance = 0.75
            let delta = seconds - expected

            let secondsString = seconds.formatted(
                .number.precision(.fractionLength(2))
            )
            let deltaString = delta.formatted(
                .number.precision(.fractionLength(2))
            )
            if abs(delta) > tolerance {
                logger.warning(
                    "Chunk duration drift: \(url.lastPathComponent, privacy: .public) — \(secondsString, privacy: .public)s (Δ \(deltaString, privacy: .public)s vs expected \(expected, privacy: .public)s)"
                )
            } else {
                logger.info(
                    "Chunk finalized: \(url.lastPathComponent, privacy: .public) — \(secondsString, privacy: .public)s (Δ \(deltaString, privacy: .public)s)"
                )
            }
        #else
            _ = url
        #endif
    }

    private func validateFinalizedChunksIfNeeded(elapsedSeconds: Int) async {
        #if DEBUG
            guard !finalizedChunkURLs.isEmpty else { return }

            var totalSeconds: Double = 0
            for url in finalizedChunkURLs {
                let asset = AVURLAsset(url: url)
                if let duration = try? await asset.load(.duration) {
                    totalSeconds += duration.seconds
                }
            }

            let elapsed = Double(elapsedSeconds)
            let delta = totalSeconds - elapsed
            let tolerance = 1.0

            let totalString = totalSeconds.formatted(
                .number.precision(.fractionLength(2))
            )
            let elapsedString = elapsed.formatted(
                .number.precision(.fractionLength(2))
            )
            let deltaString = delta.formatted(
                .number.precision(.fractionLength(2))
            )

            if abs(delta) > tolerance {
                logger.warning(
                    "Chunk total duration mismatch — total \(totalString, privacy: .public)s vs elapsed \(elapsedString, privacy: .public)s (Δ \(deltaString, privacy: .public)s)"
                )
            } else {
                logger.info(
                    "Chunk total duration OK — total \(totalString, privacy: .public)s vs elapsed \(elapsedString, privacy: .public)s (Δ \(deltaString, privacy: .public)s)"
                )
            }
        #else
            _ = elapsedSeconds
        #endif
    }

    private func captureVideoDimensions() async -> (width: Int, height: Int) {
        await withCheckedContinuation { continuation in
            cameraService.engine.currentVideoDimensions { width, height in
                continuation.resume(returning: (width, height))
            }
        }
    }

    private func makeChunkOutputURL(index: Int) -> URL {
        let baseTimestamp =
            recordingBaseTimestamp
            ?? Date.now
            .formatted(
                .iso8601.year().month().day().time(
                    includingFractionalSeconds: false
                )
            )
            .replacing(":", with: "-")
        return makeChunkOutputURL(baseTimestamp: baseTimestamp, index: index)
    }

    private func makeChunkOutputURL(baseTimestamp: String, index: Int) -> URL {
        let chunksDirectory = sessionDirectories?.chunks
        let directory: URL
        if let chunksDirectory {
            directory = chunksDirectory
        } else {
            // Fallback so recording can still proceed even if storage layout failed.
            directory = URL.documentsDirectory.appending(
                path: "Recordings",
                directoryHint: .isDirectory
            )
            try? FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true,
                attributes: nil
            )
        }

        return directory.appending(
            path: "chunk-\(baseTimestamp)-\(index).mp4",
            directoryHint: .notDirectory
        )
    }

    private func persistFinalizedChunks(_ chunks: [FinalizedCameraChunk], resolution: String? = nil) async {
        for chunk in chunks {
            finalizedChunkURLs.append(chunk.url)
            await persistFinalizedChunkIfNeeded(chunk, resolution: resolution)
        }
    }

    private func persistFinalizedChunkIfNeeded(_ captured: FinalizedCameraChunk, resolution: String?) async {
        let url = captured.url
        guard let sessionId = currentSessionID else { return }
        guard let index = chunkIndexFromURL(url) else { return }

        let startTime = captured.firstFrame ?? chunkStartTimes[index] ?? .now
        var endTime = captured.lastFrameEnd ?? chunkEndTimes[index] ?? .now
        if endTime < startTime { endTime = startTime }

        let fileSizeBytes =
            (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize)
            .map { Int64($0) } ?? 0

        let chunk = VideoChunk(
            sessionId: sessionId,
            filePath: url.path,
            startTime: startTime,
            endTime: endTime,
            fileSizeBytes: fileSizeBytes,
            codec: activeVideoCodec.rawValue,
            storedRole: captured.role == .single ? nil : captured.role,
            resolution: resolution ?? lastConfiguredResolution
        )

        do {
            try applyExportProtection(to: url)
            try await database.saveVideoChunk(chunk)
            lastSegmentSavedAt = .now
            await storageService.enforceStorageCapIfNeeded(
                excludingSessionIDs: currentSessionID.map { [$0] } ?? []
            )
            await refreshStorageWarningState()
        } catch {
            logger.error(
                "Failed to persist VideoChunk: \(String(describing: error), privacy: .public)"
            )
        }
    }

    private func refreshStorageWarningState() async {
        do {
            let warningState = try await storageService.storageWarningState()
            storageWarningState = warningState

            if case .critical = warningState,
                sessionState == .recording
            {
                pauseRecordingForCriticalStorage()
            }
        } catch {
            storageWarningState = .ok
        }
    }

    private func pauseRecordingForCriticalStorage() {
        guard sessionState == .recording, !isStopping else { return }
        togglePause()
        isPausedForStorage = true
        couldNotFreeSpace = false
    }

    /// "Free up space" in the Recording paused dialog: applies the "When full, delete" rule
    /// now (never to this drive) and resumes if that freed enough.
    func freeUpSpaceAndResume() async {
        guard isPausedForStorage, !isFreeingSpace else { return }
        isFreeingSpace = true
        defer { isFreeingSpace = false }

        do {
            let state = try await storageService.freeUpSpaceNow(
                excludingSessionIDs: currentSessionID.map { [$0] } ?? []
            )
            storageWarningState = state

            if case .critical = state {
                couldNotFreeSpace = true
                return
            }

            couldNotFreeSpace = false
            if sessionState == .paused {
                togglePause()
                await resumeTask?.value
                couldNotFreeSpace = sessionState == .paused && !isStopping
            }
        } catch {
            couldNotFreeSpace = true
        }
    }

    private func chunkIndexFromURL(_ url: URL) -> Int? {
        let name = url.deletingPathExtension().lastPathComponent
        guard let last = name.split(separator: "-").last else { return nil }
        return Int(last)
    }

    private func logRecordingOutput(url: URL, durationSeconds: Int) {
        let fileSizeBytes =
            (try? FileManager.default
            .attributesOfItem(atPath: url.path)[.size] as? NSNumber)?
            .int64Value

        if let fileSizeBytes {
            let megabytes = Double(fileSizeBytes) / 1_048_576.0
            let mbPerMinute = megabytes / (Double(durationSeconds) / 60.0)
            let megabytesString = megabytes.formatted(
                .number.precision(.fractionLength(2))
            )
            let mbPerMinuteString = mbPerMinute.formatted(
                .number.precision(.fractionLength(2))
            )
            logger.info(
                "Recording saved: \(url.path, privacy: .public) — \(megabytesString, privacy: .public) MB (\(mbPerMinuteString, privacy: .public) MB/min)"
            )
        } else {
            logger.info(
                "Recording saved: \(url.path, privacy: .public) — (size unavailable)"
            )
        }
    }

    private func applyExportProtection(to url: URL) throws {
        try (url as NSURL).setResourceValue(
            URLFileProtection.completeUntilFirstUserAuthentication,
            forKey: .fileProtectionKey
        )
    }

    private func startTimerIfNeeded() {
        recordingSpanStart = .now
        taskBag.setTimerTask(
            Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(1))
                    guard !Task.isCancelled, let self, let start = self.recordingSpanStart else { break }
                    let span = start.duration(to: .now)
                    self.elapsedSeconds = Int((self.recordedDuration + span).components.seconds)
                    if self.usesDualCamera, span >= .seconds(6) {
                        let now = Date.now
                        let rear = self.captureEngine.isFeedRecording(.rear, at: now, maximumAge: 6)
                        let front = self.captureEngine.isFeedRecording(.front, at: now, maximumAge: 6)
                        if !rear, !front {
                            Task { [weak self] in
                                guard let self else { return }
                                self.completedSessionID = await self.stopSession(reason: .interrupted)
                            }
                            return
                        }
                    }
                }
            }
        )
    }

    private func closeRecordingSpan() {
        taskBag.cancelTimerTask()
        guard let start = recordingSpanStart else { return }
        recordedDuration += start.duration(to: .now)
        recordingSpanStart = nil
        elapsedSeconds = Int(recordedDuration.components.seconds)
    }

    private func startLocationLoggingIfNeeded() {
        taskBag.setLocationLogTask(
            Task { [weak self] in
                guard let self else { return }

                await self.logCurrentLocation()
                await self.persistRecordingProgress()

                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(60))
                    guard !Task.isCancelled else { break }
                    await self.logCurrentLocation()
                    await self.persistRecordingProgress()
                }
            }
        )
    }

    private func startSpeedMonitoringIfNeeded() {
        taskBag.setSpeedMonitoringTask(
            Task { [weak self] in
                while let self, !Task.isCancelled {
                    self.processLatestLocationIfNeeded()
                    try? await Task.sleep(for: .seconds(1))
                }
            }
        )
    }

    private func processLatestLocationIfNeeded() {
        guard let location = locationService.currentLocation else { return }
        guard location.horizontalAccuracy >= 0 else { return }
        guard lastProcessedLocationTimestamp != location.timestamp else {
            return
        }

        lastProcessedLocationTimestamp = location.timestamp
        guard sessionState == .recording,
              resumedAt.map({ location.timestamp.timeIntervalSince($0) >= 0 }) ?? true
        else { return }
        videoLocationOverlay?.update(location)
        speedService.update(from: location)
        currentSpeed = speedService.currentSpeedFormatted
        updateHUDSpeedText()
        lastKnownValidLocation = location
    }

    private func logCurrentLocation() async {
        guard sessionState == .recording else { return }
        guard let sessionId = currentSessionID else { return }
        guard let currentLocation = locationService.currentLocation,
              resumedAt.map({ currentLocation.timestamp.timeIntervalSince($0) >= 0 }) ?? true
        else { return }

        let persistedLocation: CLLocation
        let isEstimated: Bool
        if currentLocation.horizontalAccuracy < 0 {
            guard let lastKnownValidLocation else { return }
            persistedLocation = lastKnownValidLocation
            isEstimated = true
        } else {
            lastKnownValidLocation = currentLocation
            persistedLocation = currentLocation
            isEstimated = false
        }

        let altitudeMetres: Double? =
            persistedLocation.verticalAccuracy < 0
            ? nil : persistedLocation.altitude
        let point = LocationPoint(
            sessionId: sessionId,
            latitude: persistedLocation.coordinate.latitude,
            longitude: persistedLocation.coordinate.longitude,
            altitudeMetres: altitudeMetres,
            speedKmh: max(0, persistedLocation.speed * 3.6),
            accuracyMetres: persistedLocation.horizontalAccuracy,
            timestamp: .now,
            isEstimated: isEstimated
        )

        do {
            try await database.saveLocationPoint(point)
        } catch {
            logger.error(
                "Failed to persist LocationPoint: \(String(describing: error), privacy: .public)"
            )
        }
    }

    private var activeDurationSeconds: TimeInterval {
        let elapsedSpan = recordingSpanStart.map { $0.duration(to: .now) } ?? .zero
        let components = (recordedDuration + elapsedSpan).components
        return Double(components.seconds) + Double(components.attoseconds) / 1e18
    }

    private func persistRecordingProgress() async {
        guard sessionState == .recording, !isStopping, let id = currentSessionID else { return }
        do {
            try await tripController.checkpointProgress(
                id: id,
                topSpeed: speedService.topSpeedKmh,
                activeDuration: activeDurationSeconds,
                recordedAt: .now
            )
        } catch {
            logger.error("Failed to persist recording progress: \(String(describing: error), privacy: .public)")
        }
    }

    private func calculateAverageSpeed(sessionId: String) async -> Double {
        do {
            let points = try await database.fetchLocationPoints(
                sessionId: sessionId
            )
            let movingPoints = points.filter { $0.speedKmh >= 2 }
            guard !movingPoints.isEmpty else { return 0 }

            let totalSpeed = movingPoints.reduce(0) { partialResult, point in
                partialResult + point.speedKmh
            }
            return totalSpeed / Double(movingPoints.count)
        } catch {
            logger.error(
                "Failed to calculate average speed: \(String(describing: error), privacy: .public)"
            )
            return 0
        }
    }

    private func updateHUDSpeedText() {
        cameraService.engine.setHUDSpeedText(
            "\(currentSpeed) \(speedUnitLabel)"
        )
    }

    private func twoDigits(_ value: Int) -> String {
        value.formatted(.number.precision(.integerLength(2)))
    }

    nonisolated private static func captureInterruptionReason(
        from notification: Notification
    ) -> String? {
        guard
            let reasonValue = notification.userInfo?[
                AVCaptureSessionInterruptionReasonKey
            ] as? Int,
            let reason = AVCaptureSession.InterruptionReason(
                rawValue: reasonValue
            )
        else {
            return nil
        }

        return switch reason {
        case .audioDeviceInUseByAnotherClient:
            "audio device in use by another client"
        case .videoDeviceInUseByAnotherClient:
            "video device in use by another client"
        case .videoDeviceNotAvailableWithMultipleForegroundApps:
            "video device unavailable with multiple foreground apps"
        case .videoDeviceNotAvailableDueToSystemPressure:
            "video device unavailable due to system pressure"
        default: "unknown capture interruption reason"
        }
    }

    nonisolated private static func captureRuntimeErrorMessage(
        from notification: Notification
    ) -> String? {
        (notification.userInfo?[AVCaptureSessionErrorKey] as? NSError)?
            .localizedDescription
    }

    nonisolated private static func captureInterruptionIsSystemPressure(
        _ notification: Notification
    ) -> Bool {
        guard
            let reasonValue = notification.userInfo?[
                AVCaptureSessionInterruptionReasonKey
            ] as? Int,
            let reason = AVCaptureSession.InterruptionReason(
                rawValue: reasonValue
            )
        else {
            return false
        }

        return reason == .videoDeviceNotAvailableDueToSystemPressure
    }

    private func clearSystemPressureWarningIfNeeded() {
        guard isSystemPressureWarningActive else { return }
        thermalMonitor.endSystemPressureWarning()
        isSystemPressureWarningActive = false
    }

    /// The quality recording uses now: Compact while the phone is warm.
    var effectiveRecordingPreset: RecordingQualityPreset {
        isThermallyThrottled ? .compact : cameraService.recordingPreset
    }

    private func syncThermalThrottleState(rotateChunkIfRecording: Bool) async {
        let shouldThrottle = thermalMonitor.shouldThrottle
        guard shouldThrottle != isThermallyThrottled else { return }

        await withCheckedContinuation { continuation in
            cameraService.engine.applyThermalThrottle(enable: shouldThrottle) {
                continuation.resume()
            }
        }

        isThermallyThrottled = shouldThrottle
        logger.warning(
            "Thermal throttle \(shouldThrottle ? "enabled" : "disabled", privacy: .public) for state \(String(describing: self.thermalMonitor.thermalState), privacy: .public)"
        )

        guard rotateChunkIfRecording, sessionState == .recording else { return }
        let dimensions = await captureVideoDimensions()
        await rotateChunk(width: dimensions.width, height: dimensions.height)
    }

    private func startThermalMonitoringIfNeeded() {
        taskBag.setThermalMonitoringTask(
            Task { [weak self] in
                guard let self else { return }
                var previousThrottle = self.thermalMonitor.shouldThrottle

                while !Task.isCancelled {
                    let shouldThrottle = self.thermalMonitor.shouldThrottle
                    if shouldThrottle != previousThrottle {
                        await self.syncThermalThrottleState(
                            rotateChunkIfRecording: true
                        )
                        previousThrottle = shouldThrottle
                    }

                    try? await Task.sleep(for: .seconds(1))
                }
            }
        )
    }

    private func startChunkRotationIfNeeded() {
        taskBag.setChunkRotationTask(
            Task { [weak self] in
                let rotationIntervalSeconds: Int = {
                    //#if DEBUG
                    //                20
                    //#else
                    5 * 60
                    //#endif
                }()
                let rotationInterval: Duration = .seconds(
                    rotationIntervalSeconds
                )

                while let self, !Task.isCancelled {
                    self.chunkRotationIntervalSeconds = rotationIntervalSeconds
                    try? await Task.sleep(for: rotationInterval)
                    guard !Task.isCancelled else { break }
                    let dimensions = await self.captureVideoDimensions()
                    await self.rotateChunk(
                        width: dimensions.width,
                        height: dimensions.height
                    )
                }
            }
        )
    }
}

@MainActor
private enum IdleTimerOwnership {
    static var currentOwnerID: UUID?
}

private final class TaskBag {
    private let timerTask = Mutex<Task<Void, Never>?>(nil)
    private let autoStopTask = Mutex<Task<Void, Never>?>(nil)
    private let chunkRotationTask = Mutex<Task<Void, Never>?>(nil)
    private let locationLogTask = Mutex<Task<Void, Never>?>(nil)
    private let speedMonitoringTask = Mutex<Task<Void, Never>?>(nil)
    private let thermalMonitoringTask = Mutex<Task<Void, Never>?>(nil)

    nonisolated func setTimerTask(_ task: Task<Void, Never>) {
        timerTask.withLock { current in
            current?.cancel()
            current = task
        }
    }

    nonisolated func cancelTimerTask() {
        timerTask.withLock { current in
            current?.cancel()
            current = nil
        }
    }

    nonisolated func setAutoStopTask(_ task: Task<Void, Never>) {
        autoStopTask.withLock { current in
            current?.cancel()
            current = task
        }
    }

    nonisolated func cancelAutoStopTask() {
        autoStopTask.withLock { current in
            current?.cancel()
            current = nil
        }
    }

    nonisolated func setChunkRotationTask(_ task: Task<Void, Never>) {
        chunkRotationTask.withLock { current in
            current?.cancel()
            current = task
        }
    }

    nonisolated func cancelChunkRotationTask() {
        chunkRotationTask.withLock { current in
            current?.cancel()
            current = nil
        }
    }

    nonisolated func setLocationLogTask(_ task: Task<Void, Never>) {
        locationLogTask.withLock { current in
            current?.cancel()
            current = task
        }
    }

    nonisolated func cancelLocationLogTask() {
        locationLogTask.withLock { current in
            current?.cancel()
            current = nil
        }
    }

    nonisolated func setSpeedMonitoringTask(_ task: Task<Void, Never>) {
        speedMonitoringTask.withLock { current in
            current?.cancel()
            current = task
        }
    }

    nonisolated func cancelSpeedMonitoringTask() {
        speedMonitoringTask.withLock { current in
            current?.cancel()
            current = nil
        }
    }

    nonisolated func setThermalMonitoringTask(_ task: Task<Void, Never>) {
        thermalMonitoringTask.withLock { current in
            current?.cancel()
            current = task
        }
    }

    nonisolated func cancelThermalMonitoringTask() {
        thermalMonitoringTask.withLock { current in
            current?.cancel()
            current = nil
        }
    }

    nonisolated deinit {
        cancelTimerTask()
        cancelAutoStopTask()
        cancelChunkRotationTask()
        cancelLocationLogTask()
        cancelSpeedMonitoringTask()
        cancelThermalMonitoringTask()
    }
}
