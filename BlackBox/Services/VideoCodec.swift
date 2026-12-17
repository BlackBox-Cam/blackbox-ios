internal import AVFoundation
import CoreMedia
import VideoToolbox

enum VideoCodec: String, Sendable {
    case hevc
    case h264

    var avVideoCodecType: AVVideoCodecType {
        switch self {
        case .hevc: .hevc
        case .h264: .h264
        }
    }
}

enum VideoCodecDetector {
    static func preferredCodecForRecording() -> VideoCodec {
        supportsHardwareHEVCEncoding() ? .hevc : .h264
    }

    static func supportsHardwareHEVCEncoding(width: Int32 = 1920, height: Int32 = 1080) -> Bool {
        var compressionSession: VTCompressionSession?

        let encoderSpecification: [CFString: Any] = [
            kVTVideoEncoderSpecification_RequireHardwareAcceleratedVideoEncoder: kCFBooleanTrue as Any
        ]

        let status = VTCompressionSessionCreate(
            allocator: kCFAllocatorDefault,
            width: width,
            height: height,
            codecType: kCMVideoCodecType_HEVC,
            encoderSpecification: encoderSpecification as CFDictionary,
            imageBufferAttributes: nil,
            compressedDataAllocator: nil,
            outputCallback: nil,
            refcon: nil,
            compressionSessionOut: &compressionSession
        )

        guard status == noErr, let compressionSession else {
            return false
        }

        VTCompressionSessionInvalidate(compressionSession)
        return true
    }
}

