internal import AVFoundation

nonisolated enum DualCameraDevices {
    static let isSupported = findPair() != nil

    static func findPair() -> (rear: AVCaptureDevice, front: AVCaptureDevice)? {
        guard AVCaptureMultiCamSession.isMultiCamSupported else { return nil }
        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera], mediaType: .video, position: .unspecified
        )
        guard let rear = discovery.devices.first(where: { $0.position == .back }),
              let front = discovery.devices.first(where: { $0.position == .front }),
              discovery.supportedMultiCamDeviceSets.contains(where: { $0.contains(rear) && $0.contains(front) }),
              format(for: rear) != nil, format(for: front) != nil
        else { return nil }
        return (rear, front)
    }

    static func format(for device: AVCaptureDevice) -> AVCaptureDevice.Format? {
        device.formats.first { format in
            let size = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
            return format.isMultiCamSupported && size.width == 1280 && size.height == 720 &&
                format.videoSupportedFrameRateRanges.contains { $0.minFrameRate <= 24 && $0.maxFrameRate >= 24 }
        }
    }
}
