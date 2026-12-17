internal import AVFoundation
import SwiftUI

struct CameraPreviewRepresentable: UIViewRepresentable {
    let session: AVCaptureSession
    let cameraPosition: AVCaptureDevice.Position

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.videoGravity = .resizeAspectFill
        view.previewLayer.session = session
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {
        if uiView.previewLayer.session !== session {
            uiView.previewLayer.session = session
        }
        uiView.cameraPosition = cameraPosition
        uiView.updatePreviewOrientationIfNeeded()
    }
}

final class PreviewView: UIView {
    var cameraPosition: AVCaptureDevice.Position = .back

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
        guard let connection = previewLayer.connection else { return }
        guard let interfaceOrientation = window?.windowScene?.interfaceOrientation else { return }

        let rotationAngle = rotationAngle(for: interfaceOrientation)
        guard connection.isVideoRotationAngleSupported(rotationAngle) else { return }
        guard connection.videoRotationAngle != rotationAngle else { return }

        connection.videoRotationAngle = rotationAngle
    }

    private func rotationAngle(for interfaceOrientation: UIInterfaceOrientation) -> CGFloat {
        switch interfaceOrientation {
        case .portrait, .portraitUpsideDown, .landscapeLeft, .unknown:
            cameraPosition == .front ? 0 : 180
        case .landscapeRight:
            cameraPosition == .front ? 180 : 0
        @unknown default:
            cameraPosition == .front ? 0 : 180
        }
    }
}
