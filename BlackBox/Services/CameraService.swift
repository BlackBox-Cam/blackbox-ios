import AVFoundation
import Observation

@MainActor
@Observable
final class CameraService: CameraServiceProtocol {
    private(set) var isRunning: Bool = false
    private(set) var currentPosition: AVCaptureDevice.Position

    let engine: CaptureEngine

    init(engine: CaptureEngine = CaptureEngine(), defaultPosition: AVCaptureDevice.Position = .back) {
        self.engine = engine
        self.currentPosition = defaultPosition
    }

    func configure(
        defaultPosition: AVCaptureDevice.Position,
        delegate: any AVCaptureVideoDataOutputSampleBufferDelegate & AVCaptureAudioDataOutputSampleBufferDelegate
    ) {
        currentPosition = defaultPosition
        engine.configure(defaultPosition: defaultPosition, delegate: delegate)
    }

    func start() {
        engine.start { [weak self] in
            Task { @MainActor in
                self?.isRunning = true
            }
        }
    }

    func stop() {
        engine.stop { [weak self] in
            Task { @MainActor in
                self?.isRunning = false
            }
        }
    }

    func toggleCamera() {
        engine.toggleCamera { [weak self] newPosition in
            Task { @MainActor in
                self?.currentPosition = newPosition
            }
        }
    }
}

