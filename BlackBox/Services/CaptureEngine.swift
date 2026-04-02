import AVFoundation

/// AVFoundation capture engine.
///
/// `@unchecked Sendable` is required because AVFoundation capture must run on dedicated serial GCD queues.
/// Safety invariant: all mutable state is accessed exclusively on `sessionQueue`.
final class CaptureEngine: @unchecked Sendable {
    // The project enables default MainActor isolation, but AVFoundation capture must run off-main.
    // Safety invariant: all access to `captureSession` occurs on `sessionQueue`.
    //
    // Usage contract:
    // - OK: pass `captureSession` as a reference for preview (e.g. `AVCaptureVideoPreviewLayer(session:)`).
    // - NOT OK: call `startRunning()`, `stopRunning()`, `beginConfiguration()`, mutate inputs/outputs, etc.
    //   from outside `CaptureEngine`. All AVFoundation session operations must happen on `sessionQueue`.
    nonisolated(unsafe) let captureSession = AVCaptureSession()

    private final class SampleBufferDelegateBox: @unchecked Sendable {
        nonisolated(unsafe) let delegate: any AVCaptureVideoDataOutputSampleBufferDelegate & AVCaptureAudioDataOutputSampleBufferDelegate

        nonisolated init(
            _ delegate: any AVCaptureVideoDataOutputSampleBufferDelegate & AVCaptureAudioDataOutputSampleBufferDelegate
        ) {
            self.delegate = delegate
        }
    }

    nonisolated private let sessionQueue = DispatchQueue(label: "blackbox.camera.session.queue")
    nonisolated private let dataOutputQueue = DispatchQueue(label: "blackbox.camera.data.queue")

    nonisolated(unsafe) private var currentPosition: AVCaptureDevice.Position = .back
    nonisolated(unsafe) private var videoInput: AVCaptureDeviceInput?

    nonisolated func configure(
        defaultPosition: AVCaptureDevice.Position,
        delegate: any AVCaptureVideoDataOutputSampleBufferDelegate & AVCaptureAudioDataOutputSampleBufferDelegate
    ) {
        let delegateBox = SampleBufferDelegateBox(delegate)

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

            // Video output
            let videoOutput = AVCaptureVideoDataOutput()
            videoOutput.alwaysDiscardsLateVideoFrames = true
            videoOutput.videoSettings = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
            ]

            if captureSession.canAddOutput(videoOutput) {
                captureSession.addOutput(videoOutput)
                videoOutput.setSampleBufferDelegate(delegateBox.delegate, queue: dataOutputQueue)
            }

            // Audio output
            let audioOutput = AVCaptureAudioDataOutput()
            if captureSession.canAddOutput(audioOutput) {
                captureSession.addOutput(audioOutput)
                audioOutput.setSampleBufferDelegate(delegateBox.delegate, queue: dataOutputQueue)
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
}
