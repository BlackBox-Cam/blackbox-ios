internal import AVFoundation
import Foundation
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
    private(set) var isSwitchingCamera = false
    private(set) var currentPosition: AVCaptureDevice.Position
    private(set) var recordingPreset: RecordingQualityPreset
    private(set) var availableZoomFactors: [CGFloat] = CameraZoomState.fallback.availableFactors
    private(set) var currentZoomFactor: CGFloat = CameraZoomState.fallback.currentFactor
    private(set) var zoomDisplayMultiplier: CGFloat = CameraZoomState.fallback.displayMultiplier

    enum PreparationError: LocalizedError {
        case cameraPermissionDenied
        case cameraUnavailable

        var errorDescription: String? {
            switch self {
            case .cameraPermissionDenied: "Allow camera access in Settings to record video."
            case .cameraUnavailable: "The camera is unavailable. Try starting the drive again."
            }
        }
    }

    @ObservationIgnored private var captureEngine: CaptureEngine?
    @ObservationIgnored private var isConfigured = false

    var engine: CaptureEngine {
        if let captureEngine { return captureEngine }
        let created = CaptureEngine()
        captureEngine = created
        return created
    }

    init(
        engine: CaptureEngine? = nil,
        defaultPosition: AVCaptureDevice.Position = .back,
        recordingPreset: RecordingQualityPreset = .compact
    ) {
        self.captureEngine = engine
        self.recordingPreset = recordingPreset
        self.currentPosition = UserDefaults.standard.object(forKey: Defaults.defaultCameraPositionKey) == nil
            ? defaultPosition
            : Defaults.loadDefaultCameraPosition()
        Defaults.saveDefaultCameraPosition(currentPosition)
    }

    func prepareForRecording(withAudio: Bool) async throws -> Bool {
        guard await Self.authorize(.video) else {
            throw PreparationError.cameraPermissionDenied
        }
        try Task.checkCancellation()

        let audioAuthorized = if withAudio {
            await Self.authorize(.audio)
        } else {
            false
        }
        try Task.checkCancellation()

        let configuration = await engine.configure(
            defaultPosition: currentPosition,
            preset: recordingPreset,
            withAudio: audioAuthorized
        )
        isConfigured = configuration.hasVideo
        guard isConfigured else { throw PreparationError.cameraUnavailable }
        refreshZoomState()
        return configuration.hasAudio
    }

    private static func authorize(_ mediaType: AVMediaType) async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: mediaType) {
        case .authorized: true
        case .notDetermined: await AVCaptureDevice.requestAccess(for: mediaType)
        default: false
        }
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
        guard isRunning, !isSwitchingCamera else { return }
        isSwitchingCamera = true
        engine.toggleCamera { [weak self] newPosition in
            Task { @MainActor in
                guard let self else { return }
                self.currentPosition = newPosition
                self.isSwitchingCamera = false
                Defaults.saveDefaultCameraPosition(newPosition)
                self.refreshZoomState()
            }
        }
    }

    func setZoomFactor(_ factor: CGFloat) {
        engine.setZoomFactor(factor) { [weak self] zoomState in
            Task { @MainActor in
                self?.applyZoomState(zoomState)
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

        guard isConfigured else {
            currentPosition = defaultPosition
            Defaults.saveDefaultCameraPosition(defaultPosition)
            return
        }

        engine.updateRecordingPreset(recordingPreset)

        if currentPosition != defaultPosition {
            engine.toggleCamera { [weak self] newPosition in
                Task { @MainActor in
                    self?.currentPosition = newPosition
                    Defaults.saveDefaultCameraPosition(newPosition)
                    self?.refreshZoomState()
                }
            }
        } else {
            Defaults.saveDefaultCameraPosition(defaultPosition)
            refreshZoomState()
        }
    }

    private func refreshZoomState() {
        engine.readZoomState { [weak self] zoomState in
            Task { @MainActor in
                self?.applyZoomState(zoomState)
            }
        }
    }

    private func applyZoomState(_ zoomState: CameraZoomState) {
        availableZoomFactors = zoomState.availableFactors
        currentZoomFactor = zoomState.currentFactor
        zoomDisplayMultiplier = zoomState.displayMultiplier
    }
}
