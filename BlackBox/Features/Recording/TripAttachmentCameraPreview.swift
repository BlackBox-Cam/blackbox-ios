internal import AVFoundation
import SwiftUI

struct TripAttachmentCameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    @Binding var rotation: CGFloat

    func makeUIView(context: Context) -> AttachmentPreviewView {
        let view = AttachmentPreviewView()
        view.preview.session = session
        view.preview.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ view: AttachmentPreviewView, context: Context) {
        view.onRotation = { angle in
            if rotation != angle { rotation = angle }
        }
    }
}

final class AttachmentPreviewView: UIView {
    var onRotation: ((CGFloat) -> Void)?
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }

    var preview: AVCaptureVideoPreviewLayer {
        guard let preview = layer as? AVCaptureVideoPreviewLayer else {
            preconditionFailure("Attachment preview requires an AVCaptureVideoPreviewLayer")
        }
        return preview
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let angle: CGFloat = switch window?.windowScene?.interfaceOrientation {
        case .landscapeLeft: 180
        case .landscapeRight: 0
        case .portraitUpsideDown: 270
        default: 90
        }
        if let connection = preview.connection, connection.isVideoRotationAngleSupported(angle) {
            connection.videoRotationAngle = angle
        }
        Task { [weak self] in self?.onRotation?(angle) }
    }
}
