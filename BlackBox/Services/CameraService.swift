import AVFoundation
import Observation

@MainActor
@Observable
final class CameraService: CameraServiceProtocol {
    private enum Defaults {
        static let defaultCameraPositionKey = "blackbox.defaultCameraPosition"

        static func loadDefaultCameraPosition() -> AVCaptureDevice.Position {
            switch UserDefaults.standard.string(forKey: defaultCameraPositionKey) {
            case "front": .front
            case "back": .back
            default: .back
            }
        }

        static func saveDefaultCameraPosition(_ position: AVCaptureDevice.Position) {
            let rawValue: String = switch position {
            case .front: "front"
            case .back: "back"
            default: "back"
            }
            UserDefaults.standard.set(rawValue, forKey: defaultCameraPositionKey)
        }
    }

    private(set) var isRunning: Bool = false
    private(set) var currentPosition: AVCaptureDevice.Position

    let engine: CaptureEngine

    init(engine: CaptureEngine = CaptureEngine(), defaultPosition: AVCaptureDevice.Position = .back) {
        self.engine = engine
        self.currentPosition = UserDefaults.standard.object(forKey: Defaults.defaultCameraPositionKey) == nil
            ? defaultPosition
            : Defaults.loadDefaultCameraPosition()
    }

    func configure(
        defaultPosition: AVCaptureDevice.Position,
        delegate: any AVCaptureVideoDataOutputSampleBufferDelegate & AVCaptureAudioDataOutputSampleBufferDelegate
    ) {
        currentPosition = defaultPosition
        Defaults.saveDefaultCameraPosition(defaultPosition)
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
                Defaults.saveDefaultCameraPosition(newPosition)
            }
        }
    }
}
