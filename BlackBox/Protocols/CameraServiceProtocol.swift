import AVFoundation

@MainActor
protocol CameraServiceProtocol {
    var isRunning: Bool { get }
    var currentPosition: AVCaptureDevice.Position { get }

    func start()
    func stop()
    func toggleCamera()
}
