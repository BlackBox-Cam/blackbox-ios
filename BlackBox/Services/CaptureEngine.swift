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
    nonisolated(unsafe) private var videoConnection: AVCaptureConnection?

    nonisolated private let currentEngine = Mutex<RecordingEngine?>(nil)

    nonisolated func setRecordingEngine(_ engine: RecordingEngine?) {
        currentEngine.withLock { $0 = engine }
    }

    nonisolated func startRecording(
        to outputURL: URL,
        width: Int,
        height: Int,
        useHEVC: Bool,
        isMuted: Bool,
        completion: @escaping @Sendable (RecordingEngine?) -> Void
    ) {
        dataOutputQueue.async { [self] in
            let engine = RecordingEngine()
            engine.setMuted(isMuted)

            do {
                try engine.startWriting(to: outputURL, width: width, height: height, useHEVC: useHEVC)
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

    nonisolated func configure(defaultPosition: AVCaptureDevice.Position) {
        sessionQueue.async { [self] in
            captureSession.beginConfiguration()

            // Default capture: 1080p/30 when available; fall back gracefully.
            if captureSession.canSetSessionPreset(.hd1920x1080) {
                captureSession.sessionPreset = .hd1920x1080
            } else if captureSession.canSetSessionPreset(.high) {
                captureSession.sessionPreset = .high
            } else if captureSession.canSetSessionPreset(.hd1280x720) {
                captureSession.sessionPreset = .hd1280x720
            }

            currentPosition = defaultPosition

            // Video input
            guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: defaultPosition),
                  let input = try? AVCaptureDeviceInput(device: camera),
                  captureSession.canAddInput(input)
            else {
                captureSession.commitConfiguration()
                return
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
                videoConnection = videoOutput.connection(with: .video)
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

            guard let newCamera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: newPosition),
                  let newInput = try? AVCaptureDeviceInput(device: newCamera)
            else {
                return
            }

            captureSession.beginConfiguration()
            if let oldInput = videoInput {
                captureSession.removeInput(oldInput)
            }

            if captureSession.canAddInput(newInput) {
                captureSession.addInput(newInput)
                videoInput = newInput
                currentPosition = newPosition
            }

            captureSession.commitConfiguration()
            completion(currentPosition)
        }
    }

    nonisolated func setVideoRotationAngle(_ angle: CGFloat) {
        sessionQueue.async { [self] in
            guard let connection = videoConnection else { return }
            guard connection.isVideoRotationAngleSupported(angle) else { return }
            connection.videoRotationAngle = angle
        }
    }
}

extension CaptureEngine: AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {
    nonisolated func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        let engine = currentEngine.withLock { $0 }
        guard let engine else { return }

        if output is AVCaptureVideoDataOutput {
            engine.appendVideoSample(sampleBuffer)
        } else {
            engine.appendAudioSample(sampleBuffer)
        }
    }
}
