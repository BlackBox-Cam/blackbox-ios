internal import AVFoundation
import OSLog
import Synchronization

/// AVFoundation capture engine.
///
/// `@unchecked Sendable` is required because AVFoundation capture must run on dedicated serial GCD queues.
/// The session queue owns graph configuration, the data queue owns writer spans, and shared values use Mutex.
final class CaptureEngine: NSObject, @unchecked Sendable {
    // The project enables default MainActor isolation, but AVFoundation capture must run off-main.
    // Safety invariant: all access to `captureSession` occurs on `sessionQueue`.
    //
    // Usage contract:
    // - OK: pass `captureSession` as a reference for preview (e.g. `AVCaptureVideoPreviewLayer(session:)`).
    // - NOT OK: call `startRunning()`, `stopRunning()`, `beginConfiguration()`, mutate inputs/outputs, etc.
    //   from outside `CaptureEngine`. All AVFoundation session operations must happen on `sessionQueue`.
    nonisolated(unsafe) let captureSession: AVCaptureSession
    nonisolated let isDualCamera: Bool

    nonisolated init(dualCamera: Bool = false) {
        isDualCamera = dualCamera
        captureSession = dualCamera ? AVCaptureMultiCamSession() : AVCaptureSession()
        super.init()
    }

    nonisolated private let sessionQueue = DispatchQueue(label: "blackbox.camera.session.queue")
    nonisolated private let dataOutputQueue = DispatchQueue(label: "blackbox.camera.data.queue")
    nonisolated private let logger = Logger(subsystem: "blackbox", category: "capture-engine")

    nonisolated(unsafe) private var currentPosition: AVCaptureDevice.Position = .back
    nonisolated(unsafe) private var videoInput: AVCaptureDeviceInput?
    nonisolated(unsafe) private var audioInput: AVCaptureDeviceInput?
    nonisolated(unsafe) private var audioOutput: AVCaptureAudioDataOutput?
    nonisolated(unsafe) private var videoOutput: AVCaptureVideoDataOutput?
    nonisolated(unsafe) private var videoConnection: AVCaptureConnection?
    nonisolated(unsafe) private var frontVideoInput: AVCaptureDeviceInput?
    nonisolated(unsafe) private var frontVideoConnection: AVCaptureConnection?
    nonisolated(unsafe) private var dualPreviews: [TripVideoRole: DualCameraPreview] = [:]
    nonisolated private let disabledRoles = Mutex<Set<TripVideoRole>>([])
    nonisolated private let lastAcceptedFrames = Mutex<[TripVideoRole: Date]>([:])
    nonisolated private let dualOutputRoles = Mutex<[ObjectIdentifier: TripVideoRole]>([:])
    // Only read or replaced on dataOutputQueue alongside the corresponding writers.
    nonisolated(unsafe) private var feedProgress = DualCameraFeedProgress()
    nonisolated(unsafe) private var frameSpans: [TripVideoRole: (first: Date, end: Date)] = [:]
    // The coordinator and its observation are replaced and read on sessionQueue.
    nonisolated(unsafe) private var frontCaptureRotation: AVCaptureDevice.RotationCoordinator?
    nonisolated(unsafe) private var frontCaptureRotationObservation: NSKeyValueObservation?
    nonisolated(unsafe) private var preferredBackCameraRotation: CGFloat = 0
    nonisolated(unsafe) private var hudOverlayRenderer: HUDOverlayRenderer?
    nonisolated(unsafe) private var configuredRecordingPreset: RecordingQualityPreset = .compact
    nonisolated(unsafe) private var thermalThrottleFormat: AVCaptureDevice.Format?
    nonisolated(unsafe) private var thermalThrottleMinFrameDuration: CMTime = .invalid
    nonisolated(unsafe) private var thermalThrottleMaxFrameDuration: CMTime = .invalid
    nonisolated(unsafe) private var thermalThrottleRecordingPreset: RecordingQualityPreset?
    nonisolated private let overlayIncomplete = Mutex(false)
    nonisolated private let hud = Mutex(VideoHUDSnapshot())
    nonisolated private let appliedVideoRotation = Mutex<CGFloat>(0)
    nonisolated var previewVideoRotation: CGFloat { appliedVideoRotation.withLock { $0 } }
    nonisolated private let captureClock = Mutex<CMClock?>(nil)

    nonisolated private let writers = Mutex<[TripVideoRole: RecordingEngine]>([:])
    nonisolated private let isSwitchingCamera = Mutex<Bool>(false)
    nonisolated var cameraSwitchInProgress: Bool { isSwitchingCamera.withLock { $0 } }
    nonisolated private let isThermallyThrottled = Mutex<Bool>(false)
    nonisolated private let isReconfiguringCaptureFormat = Mutex<Bool>(false)

    nonisolated private static let preferredBackCameraTypes: [AVCaptureDevice.DeviceType] = [
        .builtInTripleCamera,
        .builtInDualWideCamera,
        .builtInDualCamera,
        .builtInWideAngleCamera
    ]

    nonisolated private static let preferredFrontCameraTypes: [AVCaptureDevice.DeviceType] = [
        .builtInTrueDepthCamera,
        .builtInWideAngleCamera
    ]

    nonisolated func setRecordingMuted(_ muted: Bool) {
        writers.withLock { writers in
            for writer in writers.values { writer.setMuted(muted) }
        }
    }

    nonisolated func isFeedRecording(_ role: TripVideoRole, at date: Date, maximumAge: TimeInterval = 2) -> Bool {
        lastAcceptedFrames.withLock { frames in
            guard let last = frames[role] else { return false }
            return date.timeIntervalSince(last) < maximumAge
        }
    }

    nonisolated func setHUDSpeedText(_ speedText: String) {
        hud.withLock { $0.speed = speedText }
    }

    nonisolated func setHUDLocation(_ fix: VideoHUDSnapshot.Fix) {
        hud.withLock { $0.record(fix) }
    }

    nonisolated func clearHUDLocation() {
        hud.withLock { $0.clearLocation() }
    }

    nonisolated func resetHUD(showsLocation: Bool = true) {
        hud.withLock { $0 = VideoHUDSnapshot(showsLocation: showsLocation) }
        overlayIncomplete.withLock { $0 = false }
    }

    nonisolated var videoOverlayIncomplete: Bool {
        overlayIncomplete.withLock { $0 }
    }

    nonisolated func readZoomState(
        completion: @escaping @Sendable (CameraZoomState) -> Void
    ) {
        sessionQueue.async { [self] in
            guard let device = videoInput?.device else {
                completion(CameraZoomState(availableFactors: [1], currentFactor: 1, displayMultiplier: 1))
                return
            }

            completion(Self.zoomState(for: device))
        }
    }

    nonisolated func setZoomFactor(
        _ factor: CGFloat,
        completion: @escaping @Sendable (CameraZoomState) -> Void
    ) {
        sessionQueue.async { [self] in
            guard let device = videoInput?.device else {
                completion(CameraZoomState(availableFactors: [1], currentFactor: 1, displayMultiplier: 1))
                return
            }

            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }

                let clampedFactor = min(
                    max(factor, device.minAvailableVideoZoomFactor),
                    device.maxAvailableVideoZoomFactor
                )
                device.videoZoomFactor = clampedFactor
            } catch {
                completion(Self.zoomState(for: device))
                return
            }

            completion(Self.zoomState(for: device))
        }
    }

    nonisolated func startRecording(
        to outputURL: URL,
        width: Int,
        height: Int,
        useHEVC: Bool,
        recordingPreset: RecordingQualityPreset,
        isMuted: Bool,
        completion: @escaping @Sendable (Bool) -> Void
    ) {
        dataOutputQueue.async { [self] in
            let new = makeWriters(
                to: outputURL, width: width, height: height, useHEVC: useHEVC,
                preset: recordingPreset, muted: isMuted
            )
            writers.withLock { $0 = new }
            feedProgress = DualCameraFeedProgress()
            frameSpans.removeAll()
            lastAcceptedFrames.withLock { $0.removeAll() }
            completion(!new.isEmpty)
        }
    }

    nonisolated func stopRecording(completion: @escaping @Sendable ([FinalizedCameraChunk]) -> Void) {
        dataOutputQueue.async { [self] in
            let old = replaceWriters(with: [:])
            lastAcceptedFrames.withLock { $0.removeAll() }
            finalize(old.writers, spans: old.spans, completion: completion)
        }
    }

    nonisolated func rotateChunk(
        to outputURL: URL,
        width: Int,
        height: Int,
        useHEVC: Bool,
        recordingPreset: RecordingQualityPreset,
        isMuted: Bool,
        didStartNewChunk: @escaping @Sendable (Bool) -> Void,
        didFinalizePreviousChunk: @escaping @Sendable ([FinalizedCameraChunk]) -> Void
    ) {
        dataOutputQueue.async { [self] in
            let new = makeWriters(
                to: outputURL, width: width, height: height, useHEVC: useHEVC,
                preset: recordingPreset, muted: isMuted
            )
            guard !new.isEmpty else {
                didStartNewChunk(false)
                didFinalizePreviousChunk([])
                return
            }
            let old = replaceWriters(with: new)
            didStartNewChunk(true)
            finalize(old.writers, spans: old.spans, completion: didFinalizePreviousChunk)
        }
    }

    nonisolated private func makeWriters(
        to url: URL, width: Int, height: Int, useHEVC: Bool,
        preset: RecordingQualityPreset, muted: Bool
    ) -> [TripVideoRole: RecordingEngine] {
        let roles: [TripVideoRole] = isDualCamera ? [.rear, .front] : [.single]
        let disabled = disabledRoles.withLock { $0 }
        var result: [TripVideoRole: RecordingEngine] = [:]
        for role in roles where !disabled.contains(role) {
            let writer = RecordingEngine()
            writer.setMuted(muted)
            let output = role == .single ? url : url.deletingLastPathComponent()
                .appending(path: "\(role.rawValue)-\(url.lastPathComponent)")
            do {
                try writer.startWriting(
                    to: output, width: width, height: height, useHEVC: useHEVC,
                    expectedFrameRate: preset.frameRate, averageVideoBitRate: preset.averageVideoBitRate,
                    videoBitRateCap: preset.videoBitRateCap, maxKeyFrameInterval: preset.maxKeyFrameInterval,
                    audioBitRate: preset.audioBitRate
                )
                result[role] = writer
            } catch {
                logger.error("Could not prepare the \(role.rawValue, privacy: .public) writer: \(error.localizedDescription, privacy: .public)")
            }
        }
        return result
    }

    nonisolated private func replaceWriters(with new: [TripVideoRole: RecordingEngine]) -> (
        writers: [TripVideoRole: RecordingEngine], spans: [TripVideoRole: (first: Date, end: Date)]
    ) {
        let old = writers.withLock { writers in
            let previous = writers
            writers = new
            return previous
        }
        let spans = frameSpans
        frameSpans.removeAll()
        feedProgress = DualCameraFeedProgress()
        return (old, spans)
    }

    nonisolated private func finalize(
        _ writers: [TripVideoRole: RecordingEngine],
        spans: [TripVideoRole: (first: Date, end: Date)],
        completion: @escaping @Sendable ([FinalizedCameraChunk]) -> Void
    ) {
        guard !writers.isEmpty else { completion([]); return }
        let group = DispatchGroup()
        // The Mutex must have reference lifetime across all AVAssetWriter callbacks.
        let collected = FinalizedChunks()
        for (role, writer) in writers {
            group.enter()
            writer.stopWriting(trimToLastVideoFrame: role != .single) { url in
                if let url {
                    let span = spans[role]
                    collected.values.withLock {
                        $0.append(.init(url: url, role: role, firstFrame: span?.first, lastFrameEnd: span?.end))
                    }
                }
                group.leave()
            }
        }
        group.notify(queue: dataOutputQueue) { completion(collected.values.withLock { $0 }) }
    }

    nonisolated func currentVideoDimensions(completion: @escaping @Sendable (_ width: Int, _ height: Int) -> Void) {
        sessionQueue.async { [self] in
            let preset: RecordingQualityPreset = isThermallyThrottled.withLock { $0 } ? .compact : configuredRecordingPreset
            let dimensions = preset.landscapeDimensions
            completion(dimensions.width, dimensions.height)
        }
    }

    nonisolated func configure(
        defaultPosition: AVCaptureDevice.Position,
        preset: RecordingQualityPreset,
        withAudio: Bool
    ) async -> (hasVideo: Bool, hasAudio: Bool) {
        await withCheckedContinuation { continuation in
            sessionQueue.async { [self] in
                captureSession.beginConfiguration()
                let hasVideo = videoInput != nil || (isDualCamera
                    ? configureDualVideo()
                    : configureVideo(defaultPosition: defaultPosition, preset: preset))
                let hasAudio = hasVideo && configureAudio(enabled: withAudio)
                if isDualCamera, hasVideo {
                    for (role, preview) in dualPreviews { attachDualPreview(preview, role: role) }
                }
                captureSession.commitConfiguration()
                applyPreferredVideoRotation()
                if isDualCamera, hasVideo {
                    for preview in dualPreviews.values { notifyDualPreviewConnected(preview) }
                }
                let fitsHardwareBudget = (captureSession as? AVCaptureMultiCamSession).map {
                    $0.hardwareCost <= 1 && $0.systemPressureCost <= 1
                } ?? true
                captureClock.withLock { $0 = captureSession.synchronizationClock }
                continuation.resume(returning: (hasVideo && fitsHardwareBudget, hasAudio))
            }
        }
    }

    nonisolated func connectDualPreview(_ preview: DualCameraPreview, role: TripVideoRole) {
        sessionQueue.async { [self] in
            captureSession.beginConfiguration()
            if let previous = dualPreviews.updateValue(preview, forKey: role),
               let connection = previous.layer.connection {
                captureSession.removeConnection(connection)
            }
            attachDualPreview(preview, role: role)
            captureSession.commitConfiguration()
            notifyDualPreviewConnected(preview)
        }
    }

    nonisolated private func notifyDualPreviewConnected(_ preview: DualCameraPreview) {
        Task { @MainActor in preview.onConnected() }
    }

    nonisolated func disconnectDualPreview(_ preview: DualCameraPreview, role: TripVideoRole) {
        sessionQueue.async { [self] in
            guard dualPreviews[role] === preview else { return }
            dualPreviews[role] = nil
            guard let connection = preview.layer.connection else { return }
            captureSession.beginConfiguration()
            captureSession.removeConnection(connection)
            captureSession.commitConfiguration()
        }
    }

    nonisolated private func attachDualPreview(_ preview: DualCameraPreview, role: TripVideoRole) {
        let input = role == .front ? frontVideoInput : videoInput
        guard preview.layer.connection == nil, let port = input?.ports.first(where: { $0.mediaType == .video })
        else { return }
        let connection = AVCaptureConnection(inputPort: port, videoPreviewLayer: preview.layer)
        if captureSession.canAddConnection(connection) { captureSession.addConnection(connection) }
    }

    nonisolated private func configureDualVideo() -> Bool {
        guard let pair = DualCameraDevices.findPair() else { return false }
        captureSession.usesApplicationAudioSession = true
        captureSession.automaticallyConfiguresApplicationAudioSession = false
        do {
            let rear = try addDualVideoFeed(pair.rear)
            let front = try addDualVideoFeed(pair.front)
            videoInput = rear.input
            videoOutput = rear.output
            videoConnection = rear.connection
            frontVideoInput = front.input
            frontVideoConnection = front.connection
            dualOutputRoles.withLock { roles in
                roles = [ObjectIdentifier(rear.output): .rear, ObjectIdentifier(front.output): .front]
            }
            currentPosition = .back
            configuredRecordingPreset = .compact
            hudOverlayRenderer = HUDOverlayRenderer()
            return true
        } catch {
            for output in captureSession.outputs { captureSession.removeOutput(output) }
            for input in captureSession.inputs { captureSession.removeInput(input) }
            logger.error("Could not configure dual cameras: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    nonisolated private func addDualVideoFeed(_ device: AVCaptureDevice) throws -> (
        input: AVCaptureDeviceInput, output: AVCaptureVideoDataOutput, connection: AVCaptureConnection
    ) {
        guard let format = DualCameraDevices.format(for: device) else { throw DualConfigurationError.unsupported }
        let input = try AVCaptureDeviceInput(device: device)
        let output = AVCaptureVideoDataOutput()
        guard let port = input.ports.first(where: { $0.mediaType == .video }),
              captureSession.canAddInput(input), captureSession.canAddOutput(output)
        else { throw DualConfigurationError.unsupported }
        captureSession.addInputWithNoConnections(input)
        captureSession.addOutputWithNoConnections(output)
        let connection = AVCaptureConnection(inputPorts: [port], output: output)
        guard captureSession.canAddConnection(connection) else { throw DualConfigurationError.unsupported }
        captureSession.addConnection(connection)
        try device.lockForConfiguration()
        device.activeFormat = format
        let duration = CMTime(value: 1, timescale: 24)
        device.activeVideoMinFrameDuration = duration
        device.activeVideoMaxFrameDuration = duration
        applyLandscapeAspectRatio(to: device)
        device.unlockForConfiguration()
        input.videoMinFrameDurationOverride = duration
        output.alwaysDiscardsLateVideoFrames = true
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.setSampleBufferDelegate(self, queue: dataOutputQueue)
        return (input, output, connection)
    }

    private enum DualConfigurationError: Error {
        case unsupported
    }

    nonisolated private func configureVideo(
        defaultPosition: AVCaptureDevice.Position,
        preset: RecordingQualityPreset
    ) -> Bool {
        // AudioSessionService manages the shared AVAudioSession and its mixing policy.
        captureSession.usesApplicationAudioSession = true
        captureSession.automaticallyConfiguresApplicationAudioSession = false

        if captureSession.canSetSessionPreset(preset.captureSessionPreset) {
            captureSession.sessionPreset = preset.captureSessionPreset
        } else if captureSession.canSetSessionPreset(.high) {
            captureSession.sessionPreset = .high
        }

        guard let camera = Self.preferredVideoDevice(for: defaultPosition),
              let input = try? AVCaptureDeviceInput(device: camera),
              captureSession.canAddInput(input) else { return false }

        captureSession.addInput(input)
        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.automaticallyConfiguresOutputBufferDimensions = false
        output.deliversPreviewSizedOutputBuffers = false
        output.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ]
        guard captureSession.canAddOutput(output) else {
            captureSession.removeInput(input)
            return false
        }

        captureSession.addOutput(output)
        output.setSampleBufferDelegate(self, queue: dataOutputQueue)
        videoInput = input
        videoOutput = output
        videoConnection = output.connection(with: .video)
        hudOverlayRenderer = HUDOverlayRenderer()
        currentPosition = defaultPosition
        configuredRecordingPreset = preset

        do {
            try camera.lockForConfiguration()
            defer { camera.unlockForConfiguration() }
            applyRecordingConfiguration(preset: preset, to: camera)
        } catch {
            logger.error("Failed to configure initial recording preset: \(String(describing: error), privacy: .public)")
        }
        return true
    }

    nonisolated private func configureAudio(enabled: Bool) -> Bool {
        guard enabled else {
            if let audioOutput { captureSession.removeOutput(audioOutput) }
            if let audioInput { captureSession.removeInput(audioInput) }
            audioOutput = nil
            audioInput = nil
            return false
        }

        if audioInput != nil { return true }
        guard let microphone = AVCaptureDevice.default(for: .audio),
              let input = try? AVCaptureDeviceInput(device: microphone),
              captureSession.canAddInput(input) else { return false }

        if isDualCamera { captureSession.addInputWithNoConnections(input) }
        else { captureSession.addInput(input) }
        let output = AVCaptureAudioDataOutput()
        guard captureSession.canAddOutput(output) else {
            captureSession.removeInput(input)
            return false
        }

        if isDualCamera {
            captureSession.addOutputWithNoConnections(output)
            guard let port = input.ports.first(where: { $0.mediaType == .audio }) else {
                captureSession.removeOutput(output)
                captureSession.removeInput(input)
                return false
            }
            let connection = AVCaptureConnection(inputPorts: [port], output: output)
            guard captureSession.canAddConnection(connection) else {
                captureSession.removeOutput(output)
                captureSession.removeInput(input)
                return false
            }
            captureSession.addConnection(connection)
        } else {
            captureSession.addOutput(output)
        }
        output.setSampleBufferDelegate(self, queue: dataOutputQueue)
        audioInput = input
        audioOutput = output
        return true
    }

    nonisolated func start(completion: @escaping @Sendable () -> Void) {
        sessionQueue.async { [self] in
            if !captureSession.isRunning {
                captureSession.startRunning()
            }
            captureClock.withLock { $0 = captureSession.synchronizationClock }
            completion()
        }
    }

    nonisolated func stop(completion: @escaping @Sendable () -> Void) {
        sessionQueue.async { [self] in
            if captureSession.isRunning {
                captureSession.stopRunning()
            }
            captureClock.withLock { $0 = nil }
            completion()
        }
    }

    nonisolated func toggleCamera(completion: @escaping @Sendable (AVCaptureDevice.Position) -> Void) {
        isSwitchingCamera.withLock { $0 = true }
        sessionQueue.async { [self] in
            let newPosition: AVCaptureDevice.Position = (currentPosition == .back) ? .front : .back

            guard let newCamera = Self.preferredVideoDevice(for: newPosition),
                  let newInput = try? AVCaptureDeviceInput(device: newCamera)
            else {
                isSwitchingCamera.withLock { $0 = false }
                completion(currentPosition)
                return
            }

            captureSession.beginConfiguration()
            let oldInput = videoInput
            if let oldInput { captureSession.removeInput(oldInput) }

            guard captureSession.canAddInput(newInput) else {
                if let oldInput, captureSession.canAddInput(oldInput) {
                    captureSession.addInput(oldInput)
                } else {
                    videoInput = nil
                }
                captureSession.commitConfiguration()
                applyPreferredVideoRotation()
                captureClock.withLock { $0 = captureSession.synchronizationClock }
                isSwitchingCamera.withLock { $0 = false }
                completion(currentPosition)
                return
            }
            captureSession.addInput(newInput)
            videoInput = newInput
            currentPosition = newPosition

            do {
                try newCamera.lockForConfiguration()
                defer { newCamera.unlockForConfiguration() }

                let targetPreset = isThermallyThrottled.withLock { throttled in
                    throttled ? .compact : configuredRecordingPreset
                }
                applyRecordingConfiguration(
                    preset: targetPreset,
                    to: newCamera
                )
            } catch {
                logger.error(
                    "Failed to configure camera after toggle: \(String(describing: error), privacy: .public)"
                )
            }

            captureSession.commitConfiguration()
            applyPreferredVideoRotation()
            captureClock.withLock { $0 = captureSession.synchronizationClock }

            // Leave a short guard window to drop transient frames delivered during reconfiguration.
            sessionQueue.asyncAfter(deadline: .now() + 0.25) { [self] in
                isSwitchingCamera.withLock { $0 = false }
                completion(currentPosition)
            }
        }
    }

    nonisolated func updateRecordingPreset(_ preset: RecordingQualityPreset) {
        sessionQueue.async { [self] in
            configuredRecordingPreset = preset
            captureSession.beginConfiguration()

            if let camera = videoInput?.device {
                do {
                    try camera.lockForConfiguration()
                    defer { camera.unlockForConfiguration() }

                    let targetPreset = isThermallyThrottled.withLock { throttled in
                        throttled ? .compact : preset
                    }
                    applyRecordingConfiguration(
                        preset: targetPreset,
                        to: camera
                    )
                    if targetPreset != preset {
                        logger.info(
                            "Recording preset updated to \(preset.rawValue, privacy: .public) while thermal throttle remains active"
                        )
                    }
                } catch {
                    logger.error(
                        "Failed to update recording preset: \(String(describing: error), privacy: .public)"
                    )
                }
            }

            captureSession.commitConfiguration()
            applyPreferredVideoRotation()
            captureClock.withLock { $0 = captureSession.synchronizationClock }
        }
    }

    nonisolated func applyThermalThrottle(
        enable: Bool,
        completion: @escaping @Sendable () -> Void = {}
    ) {
        if isDualCamera {
            let canDropFront = enable && disabledRoles.withLock { roles in
                !roles.contains(.rear) && roles.insert(.front).inserted
            }
            if canDropFront {
                sessionQueue.async { [self] in
                    frontVideoConnection?.isEnabled = false
                    completion()
                }
            } else {
                completion()
            }
            return
        }
        sessionQueue.async { [self] in
            let didChangeState = isThermallyThrottled.withLock { throttled in
                if throttled == enable {
                    return false
                }
                throttled = enable
                return true
            }

            guard didChangeState else {
                completion()
                return
            }

            guard let device = videoInput?.device else {
                logger.error("Thermal throttle change skipped because no active video device is available")
                isThermallyThrottled.withLock { $0 = !enable }
                completion()
                return
            }

            isReconfiguringCaptureFormat.withLock { $0 = true }
            captureSession.beginConfiguration()

            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }

                if enable {
                    thermalThrottleFormat = device.activeFormat
                    thermalThrottleMinFrameDuration = device.activeVideoMinFrameDuration
                    thermalThrottleMaxFrameDuration = device.activeVideoMaxFrameDuration
                    thermalThrottleRecordingPreset = configuredRecordingPreset
                    applyRecordingConfiguration(
                        preset: .compact,
                        to: device
                    )
                    logger.warning("Thermal throttle enabled; capture reconfigured to Compact (720p/24)")
                } else if
                    let format = thermalThrottleFormat,
                    let recordingPreset = thermalThrottleRecordingPreset
                {
                    restoreThermalSnapshot(
                        format: format,
                        minFrameDuration: thermalThrottleMinFrameDuration,
                        maxFrameDuration: thermalThrottleMaxFrameDuration,
                        recordingPreset: recordingPreset,
                        on: device
                    )
                    thermalThrottleFormat = nil
                    thermalThrottleMinFrameDuration = .invalid
                    thermalThrottleMaxFrameDuration = .invalid
                    thermalThrottleRecordingPreset = nil
                } else {
                    applyRecordingConfiguration(
                        preset: configuredRecordingPreset,
                        to: device
                    )
                    logger.info(
                        "Thermal throttle disabled without an exact snapshot; restored configured preset \(self.configuredRecordingPreset.rawValue, privacy: .public)"
                    )
                }
            } catch {
                logger.error(
                    "Failed to apply thermal throttle change: \(String(describing: error), privacy: .public)"
                )
                isThermallyThrottled.withLock { $0 = !enable }
            }

            captureSession.commitConfiguration()
            applyPreferredVideoRotation()
            captureClock.withLock { $0 = captureSession.synchronizationClock }
            sessionQueue.asyncAfter(deadline: .now() + 0.25) { [self] in
                isReconfiguringCaptureFormat.withLock { $0 = false }
            }
            completion()
        }
    }

    nonisolated func setPreferredBackCameraRotation(_ angle: CGFloat) {
        sessionQueue.async { [self] in
            preferredBackCameraRotation = angle
            applyPreferredVideoRotation()
        }
    }

    /// Reacquire the output connection after AVFoundation commits its configuration.
    nonisolated private func applyPreferredVideoRotation() {
        videoConnection = videoOutput?.connection(with: .video)
        let frontDevice = isDualCamera ? frontVideoInput?.device : videoInput?.device
        updateFrontCaptureRotation(for: frontDevice)
        if isDualCamera, let frontDevice, let frontVideoConnection {
            applyCaptureRotation(to: frontVideoConnection, for: frontDevice)
        }
        guard let videoConnection, let device = videoInput?.device else { return }
        applyCaptureRotation(to: videoConnection, for: device)
        appliedVideoRotation.withLock { $0 = videoConnection.videoRotationAngle }
    }

    nonisolated private func applyCaptureRotation(to connection: AVCaptureConnection, for device: AVCaptureDevice) {
        let nativeSize = CMVideoFormatDescriptionGetDimensions(device.activeFormat.formatDescription)
        // The requested aspect ratio can take effect after the next frame.
        let portraitNativeFormat = !supportsLandscapeAspectRatio(device) && nativeSize.height > nativeSize.width
        let horizon = device.position == .front ? frontCaptureRotation?.videoRotationAngleForHorizonLevelCapture : nil
        let angle = horizon.map { Self.supportedCaptureAngle($0, on: connection) } ?? Self.recordingRotation(
            backCameraAngle: preferredBackCameraRotation, position: device.position,
            portraitNativeFormat: portraitNativeFormat
        )
        if connection.videoRotationAngle != angle, connection.isVideoRotationAngleSupported(angle) {
            connection.videoRotationAngle = angle
        }
    }

    nonisolated private func updateFrontCaptureRotation(for device: AVCaptureDevice?) {
        guard let device, device.position == .front else {
            frontCaptureRotationObservation = nil
            frontCaptureRotation = nil
            return
        }
        guard frontCaptureRotation?.device !== device else { return }
        let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: nil)
        frontCaptureRotation = coordinator
        frontCaptureRotationObservation = coordinator.observe(\.videoRotationAngleForHorizonLevelCapture, options: [.new]) { [weak self] _, _ in
            guard let self else { return }
            self.sessionQueue.async { [weak self] in
                self?.applyPreferredVideoRotation()
            }
        }
    }

    nonisolated private static func supportedCaptureAngle(_ angle: CGFloat, on connection: AVCaptureConnection) -> CGFloat {
        // Keep minor changes in handset tilt from reconfiguring the video output.
        let quarterTurn = nearestQuarterTurn(angle)
        return connection.isVideoRotationAngleSupported(quarterTurn) ? quarterTurn : angle
    }

    nonisolated static func nearestQuarterTurn(_ angle: CGFloat) -> CGFloat {
        let snapped = (angle / 90).rounded() * 90
        return (snapped.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
    }

    nonisolated static func recordingRotation(
        backCameraAngle: CGFloat, position: AVCaptureDevice.Position, portraitNativeFormat: Bool = false
    ) -> CGFloat {
        let cameraOffset: CGFloat = position == .front ? 180 : 0
        let nativeOffset: CGFloat = portraitNativeFormat ? 90 : 0
        return (backCameraAngle + cameraOffset + nativeOffset).truncatingRemainder(dividingBy: 360)
    }

    nonisolated private static func preferredVideoDevice(
        for position: AVCaptureDevice.Position
    ) -> AVCaptureDevice? {
        let preferredTypes =
            switch position {
            case .front:
                preferredFrontCameraTypes
            case .back:
                preferredBackCameraTypes
            default:
                preferredBackCameraTypes
            }

        for deviceType in preferredTypes {
            if let device = AVCaptureDevice.default(
                deviceType,
                for: .video,
                position: position
            ) {
                return device
            }
        }

        return AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position)
    }

    nonisolated private static func zoomState(for device: AVCaptureDevice) -> CameraZoomState {
        let minimumFactor = device.minAvailableVideoZoomFactor
        let maximumFactor = max(device.maxAvailableVideoZoomFactor, minimumFactor)
        let displayMultiplier = device.displayVideoZoomFactorMultiplier > 0
            ? device.displayVideoZoomFactorMultiplier
            : 1

        var factors = [minimumFactor]
        factors.append(
            contentsOf: device.virtualDeviceSwitchOverVideoZoomFactors.map {
                CGFloat(truncating: $0)
            }
        )

        let recommendedUpperBound =
            device.activeFormat.systemRecommendedVideoZoomRange?.upperBound
            ?? min(device.activeFormat.videoZoomFactorUpscaleThreshold, maximumFactor)

        if recommendedUpperBound > minimumFactor {
            factors.append(min(recommendedUpperBound, maximumFactor))
        }

        let normalizedFactors = factors
            .map { min(max($0, minimumFactor), maximumFactor) }
            .sorted()
            .reduce(into: [CGFloat]()) { partialResult, factor in
                guard
                    let last = partialResult.last
                else {
                    partialResult.append(factor)
                    return
                }

                if abs(last - factor) > 0.05 {
                    partialResult.append(factor)
                }
            }

        return CameraZoomState(
            availableFactors: normalizedFactors.isEmpty ? [minimumFactor] : normalizedFactors,
            currentFactor: min(max(device.videoZoomFactor, minimumFactor), maximumFactor),
            displayMultiplier: displayMultiplier
        )
    }

    nonisolated private func applyRecordingConfiguration(
        preset: RecordingQualityPreset,
        to device: AVCaptureDevice
    ) {
        if captureSession.canSetSessionPreset(preset.captureSessionPreset) {
            captureSession.sessionPreset = preset.captureSessionPreset
        } else if captureSession.canSetSessionPreset(.high) {
            captureSession.sessionPreset = .high
        }

        if let format = Self.captureFormat(for: device, preset: preset) {
            device.activeFormat = format
        }

        applyLandscapeAspectRatio(to: device)

        let desiredFrameRate = Double(preset.frameRate)
        let desiredDuration = CMTime(value: 1, timescale: CMTimeScale(preset.frameRate))
        let supportsDesiredRate = device.activeFormat.videoSupportedFrameRateRanges.contains { range in
            range.minFrameRate <= desiredFrameRate && desiredFrameRate <= range.maxFrameRate
        }

        if supportsDesiredRate {
            device.activeVideoMinFrameDuration = desiredDuration
            device.activeVideoMaxFrameDuration = desiredDuration
        } else {
            logger.warning(
                "Active format does not support target frame rate \(preset.frameRate, privacy: .public) for preset \(preset.rawValue, privacy: .public)"
            )
        }
    }

    nonisolated private func supportsLandscapeAspectRatio(_ device: AVCaptureDevice) -> Bool {
        if #available(iOS 26, *), device.position == .front {
            return device.activeFormat.supportedDynamicAspectRatios.contains(.ratio16x9)
        }
        return false
    }

    /// Some front cameras can deliver portrait frames without changing their active format.
    nonisolated private func applyLandscapeAspectRatio(to device: AVCaptureDevice) {
        if #available(iOS 26, *), supportsLandscapeAspectRatio(device), device.dynamicAspectRatio != .ratio16x9 {
            device.setDynamicAspectRatio(.ratio16x9, completionHandler: nil)
        }
    }

    nonisolated private func restoreThermalSnapshot(
        format: AVCaptureDevice.Format,
        minFrameDuration: CMTime,
        maxFrameDuration: CMTime,
        recordingPreset: RecordingQualityPreset,
        on device: AVCaptureDevice
    ) {
        if captureSession.canSetSessionPreset(recordingPreset.captureSessionPreset) {
            captureSession.sessionPreset = recordingPreset.captureSessionPreset
        } else if captureSession.canSetSessionPreset(.high) {
            captureSession.sessionPreset = .high
        }

        let exactFormatStillAvailable = device.formats.contains { candidate in
            ObjectIdentifier(candidate) == ObjectIdentifier(format)
        }

        if exactFormatStillAvailable {
            device.activeFormat = format
            applyLandscapeAspectRatio(to: device)
            device.activeVideoMinFrameDuration = minFrameDuration
            device.activeVideoMaxFrameDuration = maxFrameDuration
            logger.info(
                "Thermal throttle disabled; restored exact pre-throttle format for preset \(recordingPreset.rawValue, privacy: .public)"
            )
        } else {
            applyRecordingConfiguration(
                preset: recordingPreset,
                to: device
            )
            logger.info(
                "Thermal throttle disabled; exact pre-throttle format unavailable, restored preset \(recordingPreset.rawValue, privacy: .public)"
            )
        }
    }

    nonisolated private static func captureFormat(
        for device: AVCaptureDevice,
        preset: RecordingQualityPreset
    ) -> AVCaptureDevice.Format? {
        let target = preset.landscapeDimensions

        let desiredFrameRate = Double(preset.frameRate)
        return device.formats.first { format in
            let dimensions = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
            guard dimensions.width == target.width, dimensions.height == target.height else {
                return false
            }

            return format.videoSupportedFrameRateRanges.contains { range in
                range.minFrameRate <= desiredFrameRate && desiredFrameRate <= range.maxFrameRate
            }
        }
    }
}

extension CaptureEngine: AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {
    nonisolated func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard !isSwitchingCamera.withLock({ $0 }) else { return }
        guard !isReconfiguringCaptureFormat.withLock({ $0 }) else { return }

        let currentWriters = writers.withLock { $0 }
        guard !currentWriters.isEmpty else { return }
        if !(output is AVCaptureVideoDataOutput) {
            let disabled = disabledRoles.withLock { $0 }
            for (role, writer) in currentWriters where !disabled.contains(role) {
                writer.appendAudioSample(sampleBuffer)
            }
            return
        }

        // Route samples by the output registered for each writer when configuring the session.
        let role = isDualCamera ? dualOutputRoles.withLock { $0[ObjectIdentifier(output)] } : .single
        guard let role, !disabledRoles.withLock({ $0.contains(role) }), let engine = currentWriters[role] else { return }

        let snapshot = hud.withLock { $0 }
        let clock = captureClock.withLock { $0 }
        let captureTime = clock.flatMap { clock -> Date? in
            let host = CMClockGetHostTimeClock()
            let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
            let hostPTS = CMSyncConvertTime(pts, from: clock, to: host)
            let offset = CMTimeGetSeconds(hostPTS - CMClockGetTime(host))
            guard offset.isFinite, abs(offset) <= 30 else { return nil }
            return Date.now.addingTimeInterval(offset)
        }
        let accepted: Bool
        if let processed = hudOverlayRenderer?.render(
            sampleBuffer: sampleBuffer, snapshot: snapshot, captureTime: captureTime,
            outputWidth: engine.videoDimensions.width, outputHeight: engine.videoDimensions.height
        ) {
            accepted = engine.appendVideoSample(processed)
        } else {
            overlayIncomplete.withLock { $0 = true }
            accepted = engine.appendVideoSample(sampleBuffer)
        }
        if isDualCamera, accepted {
            let time = captureTime ?? .now
            let end = time.addingTimeInterval(1.0 / 24)
            frameSpans[role] = (frameSpans[role]?.first ?? time, end)
            lastAcceptedFrames.withLock { $0[role] = time }
            if let stalled = feedProgress.acceptFrame(from: role, at: .now) {
                disableStalledFeed(stalled)
            }
        }
    }

    nonisolated private func disableStalledFeed(_ other: TripVideoRole) {
        guard disabledRoles.withLock({ $0.insert(other).inserted }) else { return }
        logger.warning("Stopped the \(other.rawValue, privacy: .public) feed after it stopped delivering usable video frames.")
        sessionQueue.async { [self] in
            let connection = other == .front ? frontVideoConnection : videoConnection
            connection?.isEnabled = false
        }
    }

}


private final class FinalizedChunks: Sendable {
    nonisolated let values = Mutex<[FinalizedCameraChunk]>([])
}
