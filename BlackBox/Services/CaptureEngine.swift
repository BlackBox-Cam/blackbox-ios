import AVFoundation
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

    nonisolated(unsafe) private var currentPosition: AVCaptureDevice.Position = .back
    nonisolated(unsafe) private var videoInput: AVCaptureDeviceInput?
    nonisolated(unsafe) private var audioInput: AVCaptureDeviceInput?
    nonisolated(unsafe) private var videoOutput: AVCaptureVideoDataOutput?
    nonisolated(unsafe) private var videoConnection: AVCaptureConnection?
    nonisolated(unsafe) private var desiredVideoRotationAngle: CGFloat = 90
    nonisolated(unsafe) private var hudOverlayRenderer: HUDOverlayRenderer?
    nonisolated private let hudSpeedText = Mutex<String>("0 km/h")

    nonisolated private let currentEngine = Mutex<RecordingEngine?>(nil)
    nonisolated private let isSwitchingCamera = Mutex<Bool>(false)
    nonisolated private let isRotatingChunk = Mutex<Bool>(false)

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
        hudSpeedText.withLock { current in
            current = speedText
        }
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
            guard let formatDescription = videoInput?.device.activeFormat.formatDescription else {
                completion(1920, 1080)
                return
            }

            let dimensions = CMVideoFormatDescriptionGetDimensions(formatDescription)
            let width = Int(dimensions.width)
            let height = Int(dimensions.height)

            guard let angle = videoConnection?.videoRotationAngle else {
                completion(width, height)
                return
            }

            let normalized = abs(angle).truncatingRemainder(dividingBy: 360)
            let epsilon: CGFloat = 0.5
            let shouldSwap = abs(normalized - 90) < epsilon || abs(normalized - 270) < epsilon

            if shouldSwap {
                completion(min(width, height), max(width, height))
            } else {
                completion(max(width, height), min(width, height))
            }
        }
    }

    nonisolated func configure(defaultPosition: AVCaptureDevice.Position, preset: RecordingQualityPreset) {
        sessionQueue.async { [self] in
            captureSession.beginConfiguration()

            // We manage the shared AVAudioSession explicitly via AudioSessionService.
            // Letting AVCaptureSession auto-configure it can override `.mixWithOthers`
            // and cause recording to be interrupted when other apps start playback.
            captureSession.usesApplicationAudioSession = true
            captureSession.automaticallyConfiguresApplicationAudioSession = false

            // Default capture: preset-driven; fall back gracefully.
            if captureSession.canSetSessionPreset(preset.captureSessionPreset) {
                captureSession.sessionPreset = preset.captureSessionPreset
            } else if captureSession.canSetSessionPreset(.high) {
                captureSession.sessionPreset = .high
            }

            currentPosition = defaultPosition

            // Video input
            guard let camera = Self.preferredVideoDevice(for: defaultPosition),
                  let input = try? AVCaptureDeviceInput(device: camera),
                  captureSession.canAddInput(input)
            else {
                captureSession.commitConfiguration()
                return
            }

            // Apply desired frame rate if supported.
            do {
                try camera.lockForConfiguration()
                defer { camera.unlockForConfiguration() }

                let desiredFPS = Double(preset.frameRate)
                let ranges = camera.activeFormat.videoSupportedFrameRateRanges
                if ranges.contains(where: { $0.minFrameRate <= desiredFPS && desiredFPS <= $0.maxFrameRate }) {
                    let duration = CMTime(value: 1, timescale: CMTimeScale(preset.frameRate))
                    camera.activeVideoMinFrameDuration = duration
                    camera.activeVideoMaxFrameDuration = duration
                }
            } catch {
                // If we can't set it, proceed with device defaults.
            }

            captureSession.addInput(input)
            videoInput = input

            // Audio input (microphone)
            if let microphone = AVCaptureDevice.default(for: .audio),
               let micInput = try? AVCaptureDeviceInput(device: microphone),
               captureSession.canAddInput(micInput)
            {
                captureSession.addInput(micInput)
                audioInput = micInput
            }

            // Video output
            let videoOutput = AVCaptureVideoDataOutput()
            videoOutput.alwaysDiscardsLateVideoFrames = true
            videoOutput.videoSettings = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
            ]

            if captureSession.canAddOutput(videoOutput) {
                captureSession.addOutput(videoOutput)
                videoOutput.setSampleBufferDelegate(self, queue: dataOutputQueue)
                self.videoOutput = videoOutput
                videoConnection = videoOutput.connection(with: .video)
                hudOverlayRenderer = HUDOverlayRenderer()
                if let connection = videoConnection,
                   connection.isVideoRotationAngleSupported(desiredVideoRotationAngle)
                {
                    connection.videoRotationAngle = desiredVideoRotationAngle
                }
            }

            // Audio output
            let audioOutput = AVCaptureAudioDataOutput()
            if captureSession.canAddOutput(audioOutput) {
                captureSession.addOutput(audioOutput)
                audioOutput.setSampleBufferDelegate(self, queue: dataOutputQueue)
            }

            captureSession.commitConfiguration()
        }
    }

    nonisolated func start(completion: @escaping @Sendable () -> Void) {
        sessionQueue.async { [self] in
            if !captureSession.isRunning {
                captureSession.startRunning()
            }
            completion()
        }
    }

    nonisolated func stop(completion: @escaping @Sendable () -> Void) {
        sessionQueue.async { [self] in
            if captureSession.isRunning {
                captureSession.stopRunning()
            }
            completion()
        }
    }

    nonisolated func toggleCamera(completion: @escaping @Sendable (AVCaptureDevice.Position) -> Void) {
        sessionQueue.async { [self] in
            let newPosition: AVCaptureDevice.Position = (currentPosition == .back) ? .front : .back

            guard let newCamera = Self.preferredVideoDevice(for: newPosition),
                  let newInput = try? AVCaptureDeviceInput(device: newCamera)
            else {
                return
            }

            isSwitchingCamera.withLock { $0 = true }

            captureSession.beginConfiguration()
            if let oldInput = videoInput {
                captureSession.removeInput(oldInput)
            }

            if captureSession.canAddInput(newInput) {
                captureSession.addInput(newInput)
                videoInput = newInput
                currentPosition = newPosition
            }

            // Refresh the video connection (it may change after swapping inputs) and re-apply the desired rotation
            // before committing configuration. This avoids a brief period of mis-rotated frames.
            videoConnection = videoOutput?.connection(with: .video)
            if let connection = videoConnection,
               connection.isVideoRotationAngleSupported(desiredVideoRotationAngle)
            {
                connection.videoRotationAngle = desiredVideoRotationAngle
            }

            captureSession.commitConfiguration()

            // Leave a short guard window to drop transient frames delivered during reconfiguration.
            sessionQueue.asyncAfter(deadline: .now() + 0.25) { [self] in
                isSwitchingCamera.withLock { $0 = false }
            }
            completion(currentPosition)
        }
    }

    nonisolated func updateRecordingPreset(_ preset: RecordingQualityPreset) {
        sessionQueue.async { [self] in
            captureSession.beginConfiguration()

            if captureSession.canSetSessionPreset(preset.captureSessionPreset) {
                captureSession.sessionPreset = preset.captureSessionPreset
            } else if captureSession.canSetSessionPreset(.high) {
                captureSession.sessionPreset = .high
            }

            if let camera = videoInput?.device {
                do {
                    try camera.lockForConfiguration()
                    defer { camera.unlockForConfiguration() }

                    let desiredFPS = Double(preset.frameRate)
                    let ranges = camera.activeFormat.videoSupportedFrameRateRanges
                    if ranges.contains(where: { $0.minFrameRate <= desiredFPS && desiredFPS <= $0.maxFrameRate }) {
                        let duration = CMTime(value: 1, timescale: CMTimeScale(preset.frameRate))
                        camera.activeVideoMinFrameDuration = duration
                        camera.activeVideoMaxFrameDuration = duration
                    }
                } catch {
                    // Keep current device defaults if reconfiguration fails.
                }
            }

            captureSession.commitConfiguration()
        }
    }

    nonisolated func setVideoRotationAngle(_ angle: CGFloat) {
        sessionQueue.async { [self] in
            desiredVideoRotationAngle = angle
            guard let connection = videoConnection else { return }
            guard connection.isVideoRotationAngleSupported(angle) else { return }
            connection.videoRotationAngle = angle
        }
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
}

extension CaptureEngine: AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {
    nonisolated func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard !isSwitchingCamera.withLock({ $0 }) else { return }

        let engine = currentEngine.withLock { $0 }
        guard let engine else { return }

        if output is AVCaptureVideoDataOutput {
            let speedText = hudSpeedText.withLock { $0 }
            if let processed = hudOverlayRenderer?.render(sampleBuffer: sampleBuffer, speedText: speedText) {
                engine.appendVideoSample(processed)
            } else {
                engine.appendVideoSample(sampleBuffer)
            }
        } else {
            engine.appendAudioSample(sampleBuffer)
        }
    }
}
