internal import AVFoundation
import OSLog
import Synchronization

/// AVFoundation capture engine.
///
/// `@unchecked Sendable` is required because AVFoundation capture must run on dedicated serial GCD queues.
/// Safety invariant: all mutable state is accessed exclusively on `sessionQueue`.
final class CaptureEngine: NSObject, @unchecked Sendable {
    // The project enables default MainActor isolation, but AVFoundation capture must run off-main.
    // Safety invariant: all access to `captureSession` occurs on `sessionQueue`.
    //
    // Usage contract:
    // - OK: pass `captureSession` as a reference for preview (e.g. `AVCaptureVideoPreviewLayer(session:)`).
    // - NOT OK: call `startRunning()`, `stopRunning()`, `beginConfiguration()`, mutate inputs/outputs, etc.
    //   from outside `CaptureEngine`. All AVFoundation session operations must happen on `sessionQueue`.
    nonisolated(unsafe) let captureSession = AVCaptureSession()

    nonisolated private let sessionQueue = DispatchQueue(label: "blackbox.camera.session.queue")
    nonisolated private let dataOutputQueue = DispatchQueue(label: "blackbox.camera.data.queue")
    nonisolated private let logger = Logger(subsystem: "blackbox", category: "capture-engine")

    nonisolated(unsafe) private var currentPosition: AVCaptureDevice.Position = .back
    nonisolated(unsafe) private var videoInput: AVCaptureDeviceInput?
    nonisolated(unsafe) private var audioInput: AVCaptureDeviceInput?
    nonisolated(unsafe) private var audioOutput: AVCaptureAudioDataOutput?
    nonisolated(unsafe) private var videoOutput: AVCaptureVideoDataOutput?
    nonisolated(unsafe) private var videoConnection: AVCaptureConnection?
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

    nonisolated private let currentEngine = Mutex<RecordingEngine?>(nil)
    nonisolated private let isSwitchingCamera = Mutex<Bool>(false)
    nonisolated var cameraSwitchInProgress: Bool { isSwitchingCamera.withLock { $0 } }
    nonisolated private let isRotatingChunk = Mutex<Bool>(false)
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

    nonisolated func setRecordingEngine(_ engine: RecordingEngine?) {
        currentEngine.withLock { $0 = engine }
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
        completion: @escaping @Sendable (RecordingEngine?) -> Void
    ) {
        dataOutputQueue.async { [self] in
            let engine = RecordingEngine()
            engine.setMuted(isMuted)

            do {
                try engine.startWriting(
                    to: outputURL,
                    width: width,
                    height: height,
                    useHEVC: useHEVC,
                    expectedFrameRate: recordingPreset.frameRate,
                    averageVideoBitRate: recordingPreset.averageVideoBitRate,
                    videoBitRateCap: recordingPreset.videoBitRateCap,
                    maxKeyFrameInterval: recordingPreset.maxKeyFrameInterval,
                    audioBitRate: recordingPreset.audioBitRate
                )
                currentEngine.withLock { $0 = engine }
                completion(engine)
            } catch {
                completion(nil)
            }
        }
    }

    nonisolated func stopRecording(completion: @escaping @Sendable (URL?) -> Void) {
        dataOutputQueue.async { [self] in
            let engine = currentEngine.withLock { current in
                let old = current
                current = nil
                return old
            }

            guard let engine else {
                completion(nil)
                return
            }

            engine.stopWriting { outputURL in
                completion(outputURL)
            }
        }
    }

    nonisolated func rotateChunk(
        to outputURL: URL,
        width: Int,
        height: Int,
        useHEVC: Bool,
        recordingPreset: RecordingQualityPreset,
        isMuted: Bool,
        didStartNewChunk: @escaping @Sendable (RecordingEngine?) -> Void,
        didFinalizePreviousChunk: @escaping @Sendable (URL?) -> Void
    ) {
        dataOutputQueue.async { [self] in
            let shouldProceed = isRotatingChunk.withLock { rotating in
                if rotating { return false }
                rotating = true
                return true
            }
            guard shouldProceed else {
                didStartNewChunk(nil)
                didFinalizePreviousChunk(nil)
                return
            }

            defer { isRotatingChunk.withLock { $0 = false } }

            // Start the new engine first, then atomically swap so new frames go to the new chunk.
            let newEngine = RecordingEngine()
            newEngine.setMuted(isMuted)

            do {
                try newEngine.startWriting(
                    to: outputURL,
                    width: width,
                    height: height,
                    useHEVC: useHEVC,
                    expectedFrameRate: recordingPreset.frameRate,
                    averageVideoBitRate: recordingPreset.averageVideoBitRate,
                    videoBitRateCap: recordingPreset.videoBitRateCap,
                    maxKeyFrameInterval: recordingPreset.maxKeyFrameInterval,
                    audioBitRate: recordingPreset.audioBitRate
                )
            } catch {
                didStartNewChunk(nil)
                didFinalizePreviousChunk(nil)
                return
            }

            let oldEngine = currentEngine.withLock { current in
                let old = current
                current = newEngine
                return old
            }

            didStartNewChunk(newEngine)

            guard let oldEngine else {
                didFinalizePreviousChunk(nil)
                return
            }

            oldEngine.stopWriting { previousURL in
                didFinalizePreviousChunk(previousURL)
            }
        }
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
                let hasVideo = videoInput != nil || configureVideo(defaultPosition: defaultPosition, preset: preset)
                let hasAudio = hasVideo && configureAudio(enabled: withAudio)
                captureSession.commitConfiguration()
                applyPreferredVideoRotation()
                captureClock.withLock { $0 = captureSession.synchronizationClock }
                continuation.resume(returning: (hasVideo, hasAudio))
            }
        }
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

        captureSession.addInput(input)
        let output = AVCaptureAudioDataOutput()
        guard captureSession.canAddOutput(output) else {
            captureSession.removeInput(input)
            return false
        }

        captureSession.addOutput(output)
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
        guard let videoConnection, let device = videoInput?.device else { return }
        let nativeSize = CMVideoFormatDescriptionGetDimensions(device.activeFormat.formatDescription)
        // A dynamic aspect-ratio change takes effect on a later frame. Base rotation on
        // the requested landscape geometry so a pending portrait frame cannot flip the angle.
        let portraitNativeFormat = !supportsLandscapeAspectRatio(device) && nativeSize.height > nativeSize.width
        updateFrontCaptureRotation(for: device)
        let angle = frontCaptureRotation.map {
            Self.supportedCaptureAngle($0.videoRotationAngleForHorizonLevelCapture, on: videoConnection)
        } ?? Self.recordingRotation(
            backCameraAngle: preferredBackCameraRotation, position: currentPosition,
            portraitNativeFormat: portraitNativeFormat
        )
        if videoConnection.videoRotationAngle != angle, videoConnection.isVideoRotationAngleSupported(angle) {
            videoConnection.videoRotationAngle = angle
        }
        appliedVideoRotation.withLock { $0 = videoConnection.videoRotationAngle }
    }

    nonisolated private func updateFrontCaptureRotation(for device: AVCaptureDevice) {
        guard device.position == .front else {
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

        let engine = currentEngine.withLock { $0 }
        guard let engine else { return }

        if output is AVCaptureVideoDataOutput {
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
            if let processed = hudOverlayRenderer?.render(
                sampleBuffer: sampleBuffer, snapshot: snapshot, captureTime: captureTime,
                outputWidth: engine.videoDimensions.width, outputHeight: engine.videoDimensions.height
            ) {
                engine.appendVideoSample(processed)
            } else {
                overlayIncomplete.withLock { $0 = true }
                engine.appendVideoSample(sampleBuffer)
            }
        } else {
            engine.appendAudioSample(sampleBuffer)
        }
    }
}
