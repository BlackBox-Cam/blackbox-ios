@preconcurrency internal import AVFoundation

/// Joins stretches of video files, in order, into one composition: used for the Review preview
/// and for the merge itself, so what plays is what gets saved.
enum MergeCompositionBuilder {
    enum BuildError: LocalizedError {
        case nothingToJoin
        case cannotCreateTracks

        var errorDescription: String? {
            switch self {
            case .nothingToJoin: "There's nothing to merge."
            case .cannotCreateTracks: "Couldn't prepare the video for merging."
            }
        }
    }

    nonisolated static func build(from segments: [MergeSegment]) async throws -> AVMutableComposition {
        guard !segments.isEmpty else { throw BuildError.nothingToJoin }

        return try await withCheckedThrowingContinuation { continuation in
            Task.detached(priority: .userInitiated) {
                do {
                    let composition = AVMutableComposition()

                    guard
                        let videoTrack = composition.addMutableTrack(
                            withMediaType: .video,
                            preferredTrackID: kCMPersistentTrackID_Invalid
                        ),
                        let audioTrack = composition.addMutableTrack(
                            withMediaType: .audio,
                            preferredTrackID: kCMPersistentTrackID_Invalid
                        )
                    else {
                        throw BuildError.cannotCreateTracks
                    }

                    var cursor = CMTime.zero
                    var hasTransform = false

                    for segment in segments {
                        try Task.checkCancellation()

                        let asset = AVURLAsset(url: segment.url)
                        let assetDuration = try await asset.load(.duration)
                        let start = CMTime(seconds: segment.startSeconds, preferredTimescale: 600)
                        let requested = CMTime(seconds: segment.durationSeconds, preferredTimescale: 600)
                        // Never ask for more than the file holds.
                        let available = CMTimeSubtract(assetDuration, start)
                        let duration = CMTimeMinimum(requested, available)
                        guard duration > .zero else { continue }

                        let range = CMTimeRange(start: start, duration: duration)

                        if let sourceVideo = try await asset.loadTracks(withMediaType: .video).first {
                            try videoTrack.insertTimeRange(range, of: sourceVideo, at: cursor)
                            if !hasTransform {
                                videoTrack.preferredTransform = try await sourceVideo.load(.preferredTransform)
                                hasTransform = true
                            }
                        }

                        if let sourceAudio = try await asset.loadTracks(withMediaType: .audio).first {
                            try audioTrack.insertTimeRange(range, of: sourceAudio, at: cursor)
                        }

                        cursor = CMTimeAdd(cursor, duration)
                    }

                    guard cursor > .zero else { throw BuildError.nothingToJoin }

                    // Recordings made with audio off have no sound to join.
                    if audioTrack.segments.isEmpty {
                        composition.removeTrack(audioTrack)
                    }

                    continuation.resume(returning: composition)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}
