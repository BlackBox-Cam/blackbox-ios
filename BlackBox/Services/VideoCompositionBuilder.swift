@preconcurrency internal import AVFoundation

enum VideoCompositionBuilder {
    enum CompositionError: Error, LocalizedError {
        case cannotCreateTracks
        case noChunksProvided

        var errorDescription: String? {
            switch self {
            case .cannotCreateTracks:
                return "Failed to create composition tracks"
            case .noChunksProvided:
                return "No video chunks to play"
            }
        }
    }

    nonisolated static func build(from urls: [URL]) async throws -> AVMutableComposition {
        try await buildWithDurations(from: urls).composition
    }

    nonisolated static func buildWithDurations(
        from urls: [URL]
    ) async throws -> (composition: AVMutableComposition, durations: [Double]) {
        guard !urls.isEmpty else {
            throw CompositionError.noChunksProvided
        }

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
                        throw CompositionError.cannotCreateTracks
                    }

                    var currentTime = CMTime.zero
                    var durations: [Double] = []

                    for url in urls {
                        let asset = AVURLAsset(url: url)
                        let duration = try await asset.load(.duration)
                        let timeRange = CMTimeRange(start: .zero, duration: duration)

                        if let sourceVideoTrack = try await asset.loadTracks(withMediaType: .video).first {
                            try videoTrack.insertTimeRange(timeRange, of: sourceVideoTrack, at: currentTime)
                        }

                        if let sourceAudioTrack = try await asset.loadTracks(withMediaType: .audio).first {
                            try audioTrack.insertTimeRange(timeRange, of: sourceAudioTrack, at: currentTime)
                        }

                        durations.append(duration.seconds)
                        currentTime = CMTimeAdd(currentTime, duration)
                    }

                    continuation.resume(returning: (composition, durations))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}
