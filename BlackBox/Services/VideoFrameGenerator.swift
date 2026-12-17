@preconcurrency internal import AVFoundation
import UIKit

/// Still frames from video files: drive and clip thumbnails, and Trim's filmstrip.
/// Work runs off the main actor.
enum VideoFrameGenerator {
    /// Size used for list and card thumbnails (2× the largest place they're drawn).
    nonisolated static let thumbnailSize = CGSize(width: 320, height: 180)

    /// A JPEG of the frame `seconds` into the video (earlier for very short videos).
    nonisolated static func jpegData(
        from url: URL,
        atSeconds seconds: Double = 1,
        maximumSize: CGSize = thumbnailSize
    ) async throws -> Data {
        try await Task.detached(priority: .utility) {
            let asset = AVURLAsset(url: url)
            let duration = try await asset.load(.duration).seconds
            let frameSeconds = duration.isFinite ? min(seconds, duration / 2) : 0
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = maximumSize
            let cgImage = try await generator.image(at: CMTime(seconds: frameSeconds, preferredTimescale: 600)).image
            guard let data = UIImage(cgImage: cgImage).jpegData(compressionQuality: 0.8) else {
                throw CocoaError(.coderInvalidValue)
            }
            return data
        }.value
    }

    /// `count` frames spread evenly across the videos at `urls`, played back to back.
    nonisolated static func filmstrip(
        from urls: [URL],
        count: Int,
        maximumSize: CGSize = CGSize(width: 120, height: 120)
    ) async throws -> [UIImage] {
        guard count > 0, !urls.isEmpty else { return [] }

        return try await Task.detached(priority: .utility) {
            let asset: AVAsset
            if urls.count == 1, let url = urls.first {
                asset = AVURLAsset(url: url)
            } else {
                asset = try await VideoCompositionBuilder.build(from: urls)
            }

            let duration = try await asset.load(.duration).seconds
            guard duration.isFinite, duration > 0 else { return [] }

            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = maximumSize
            // Exact frames aren't needed for a strip; a tolerance makes it much faster.
            let tolerance = CMTime(seconds: duration / Double(count) / 2, preferredTimescale: 600)
            generator.requestedTimeToleranceBefore = tolerance
            generator.requestedTimeToleranceAfter = tolerance

            var images: [UIImage] = []
            for index in 0..<count {
                try Task.checkCancellation()
                let seconds = duration * (Double(index) + 0.5) / Double(count)
                let cgImage = try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image
                images.append(UIImage(cgImage: cgImage))
            }
            return images
        }.value
    }
}
