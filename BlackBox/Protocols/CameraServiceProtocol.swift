internal import AVFoundation

@MainActor
protocol CameraServiceProtocol {
    var isRunning: Bool { get }
    var currentPosition: AVCaptureDevice.Position { get }
    var availableZoomFactors: [CGFloat] { get }
    var currentZoomFactor: CGFloat { get }
    var zoomDisplayMultiplier: CGFloat { get }

    /// Capture/recording engine used by recording flows.
    var engine: CaptureEngine { get }

    /// Current recording preset (resolution/fps/bitrate behavior).
    var recordingPreset: RecordingQualityPreset { get }

    func start()
    func stop()
    func toggleCamera()
    func setZoomFactor(_ factor: CGFloat)
    func applySettings(
        defaultPosition: AVCaptureDevice.Position,
        recordingPreset: RecordingQualityPreset
    )
}
