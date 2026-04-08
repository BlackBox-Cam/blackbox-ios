import AVFoundation

@MainActor
protocol CameraServiceProtocol {
    var isRunning: Bool { get }
    var currentPosition: AVCaptureDevice.Position { get }

    /// Capture/recording engine used by recording flows.
    var engine: CaptureEngine { get }

    /// Current recording preset (resolution/fps/bitrate behavior).
    var recordingPreset: RecordingQualityPreset { get }

    func start()
    func stop()
    func toggleCamera()
    func applySettings(
        defaultPosition: AVCaptureDevice.Position,
        recordingPreset: RecordingQualityPreset
    )
}
