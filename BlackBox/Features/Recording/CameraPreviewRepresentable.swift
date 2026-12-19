internal import AVFoundation
import SwiftUI

struct CameraPreviewRepresentable: UIViewRepresentable {
    let session: AVCaptureSession
    let captureEngine: CaptureEngine
    let isSwitchingCamera: Bool

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.captureEngine = captureEngine
        view.isSwitchingCamera = isSwitchingCamera
        view.previewLayer.videoGravity = .resizeAspectFill
        view.previewLayer.session = session
        view.updatePreviewOrientationIfNeeded()
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {
        uiView.isSwitchingCamera = isSwitchingCamera
        guard !isSwitchingCamera else { return }
        if uiView.previewLayer.session !== session {
            uiView.previewLayer.session = session
        }
        uiView.captureEngine = captureEngine
        uiView.updatePreviewOrientationIfNeeded()
    }
}

final class PreviewView: UIView {
    var captureEngine: CaptureEngine?
    var isSwitchingCamera = false
    private var rotationCoordinator: AVCaptureDevice.RotationCoordinator?
    private var rotationObservation: NSKeyValueObservation?

    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }

    var previewLayer: AVCaptureVideoPreviewLayer {
        guard let previewLayer = layer as? AVCaptureVideoPreviewLayer else {
            fatalError("PreviewView.layer is expected to be an AVCaptureVideoPreviewLayer")
        }
        return previewLayer
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        previewLayer.frame = bounds
        updatePreviewOrientationIfNeeded()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        updatePreviewOrientationIfNeeded()
    }

    func updatePreviewOrientationIfNeeded() {
        guard !isSwitchingCamera, captureEngine?.cameraSwitchInProgress != true,
              let connection = previewLayer.connection else { return }
        let device = connection.inputPorts
            .first { $0.mediaType == .video }
            .flatMap { ($0.input as? AVCaptureDeviceInput)?.device }

        if let device, rotationCoordinator?.device !== device {
            rotationObservation = nil
            let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: previewLayer)
            rotationCoordinator = coordinator
            rotationObservation = coordinator.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.new]) { [weak self] _, _ in
                Task { @MainActor [weak self] in
                    self?.updatePreviewOrientationIfNeeded()
                }
            }
        } else if device == nil {
            rotationObservation = nil
            rotationCoordinator = nil
        }

        let angle = rotationCoordinator?.videoRotationAngleForHorizonLevelPreview
            ?? captureEngine?.previewVideoRotation
        guard let angle, connection.isVideoRotationAngleSupported(angle),
              connection.videoRotationAngle != angle else { return }
        connection.videoRotationAngle = angle
    }
}
