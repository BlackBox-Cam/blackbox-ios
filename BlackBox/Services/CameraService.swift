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
    let recordingPreset: RecordingQualityPreset

    init(
        engine: CaptureEngine = CaptureEngine(),
        defaultPosition: AVCaptureDevice.Position = .back,
        recordingPreset: RecordingQualityPreset = .compact
    ) {
        self.engine = engine
        self.recordingPreset = recordingPreset
        self.currentPosition = UserDefaults.standard.object(forKey: Defaults.defaultCameraPositionKey) == nil
            ? defaultPosition
            : Defaults.loadDefaultCameraPosition()
        Defaults.saveDefaultCameraPosition(currentPosition)
        engine.configure(defaultPosition: currentPosition, preset: recordingPreset)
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
