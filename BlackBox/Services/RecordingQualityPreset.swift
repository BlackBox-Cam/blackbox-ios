internal import AVFoundation

enum RecordingQualityPreset: String, CaseIterable, Sendable {
    case high
    case standard
    case compact

    /// The AVCaptureSession preset used for camera capture.
    nonisolated var captureSessionPreset: AVCaptureSession.Preset {
        switch self {
        case .high:
            .hd1920x1080
        case .standard, .compact:
            .hd1280x720
        }
    }

    nonisolated var landscapeDimensions: (width: Int, height: Int) {
        self == .high ? (1920, 1080) : (1280, 720)
    }

    /// Expected source frame rate for encoder configuration.
    nonisolated var frameRate: Int {
        switch self {
        case .high, .standard:
            30
        case .compact:
            24
        }
    }

    /// Video average bitrate target (bps).
    ///
    /// Bitrate behavior: avg < cap (VBR-ish), with cap enforced via `AVVideoDataRateLimitsKey`.
    nonisolated var averageVideoBitRate: Int {
        switch self {
        case .high, .standard:
            Int(Double(videoBitRateCap) * 0.75)
        case .compact:
            Int(Double(videoBitRateCap) * 0.6)
        }
    }

    /// Video bitrate cap (bps) — midpoint cap used as a ceiling.
    nonisolated var videoBitRateCap: Int {
        switch self {
        case .high:
            5_500_000
        case .standard:
            2_200_000
        case .compact:
            900_000
        }
    }

    /// Audio encoder bitrate (bps).
    nonisolated var audioBitRate: Int {
        64_000
    }

    /// Key frame interval for better seeking + bitrate stability.
    nonisolated var keyFrameIntervalSeconds: Int {
        2
    }

    nonisolated var maxKeyFrameInterval: Int {
        keyFrameIntervalSeconds * frameRate
    }
}
