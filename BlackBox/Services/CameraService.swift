import AVFoundation
import Observation

@MainActor
@Observable
final class CameraService: CameraServiceProtocol {
    private enum Defaults {
        static let defaultCameraPositionKey = "blackbox.defaultCameraPosition"

        static func loadDefaultCameraPosition() -> AVCaptureDevice.Position {
            switch UserDefaults.standard.string(forKey: defaultCameraPositionKey) {
            case CameraSelection.front.rawValue : .front
            case CameraSelection.back.rawValue : .back
            default: .back
            }
        }

        static func saveDefaultCameraPosition(_ position: AVCaptureDevice.Position) {
            let rawValue: String = switch position {
            case .front: CameraSelection.front.rawValue
            case .back: CameraSelection.back.rawValue
            default: CameraSelection.back.rawValue
            }
            UserDefaults.standard.set(rawValue, forKey: defaultCameraPositionKey)
        }
    }

    private(set) var isRunning: Bool = false
    private(set) var currentPosition: AVCaptureDevice.Position
    private(set) var recordingPreset: RecordingQualityPreset

    let engine: CaptureEngine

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

    func applySettings(
        defaultPosition: AVCaptureDevice.Position,
        recordingPreset: RecordingQualityPreset
    ) {
        self.recordingPreset = recordingPreset

        guard !isRunning else {
            Defaults.saveDefaultCameraPosition(defaultPosition)
            return
        }

        engine.updateRecordingPreset(recordingPreset)

        if currentPosition != defaultPosition {
            engine.toggleCamera { [weak self] newPosition in
                Task { @MainActor in
                    self?.currentPosition = newPosition
                    Defaults.saveDefaultCameraPosition(newPosition)
                }
            }
        } else {
            Defaults.saveDefaultCameraPosition(defaultPosition)
        }
    }
}
