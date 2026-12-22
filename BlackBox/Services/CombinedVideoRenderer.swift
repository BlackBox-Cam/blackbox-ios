internal import AVFoundation
import Foundation

@MainActor
enum CombinedVideoRenderer {
    enum RenderError: LocalizedError {
        case noFootage
        case cannotCreateTracks
        case insufficientSpace
        case exportUnavailable
        case invalidLayout
        case encodingFailed(Error)
        case insertionFailed(TripVideoRole, Error)

        var errorDescription: String? {
            switch self {
            case .noFootage: "No original camera footage is available."
            case .cannotCreateTracks: "The combined video tracks could not be created."
            case .insufficientSpace: "Free up storage, then retry the combined video."
            case .exportUnavailable: "The combined video could not be exported."
            case .invalidLayout: "The combined video timeline could not be composed."
            case .encodingFailed(let error): error.localizedDescription
            case .insertionFailed(let role, _): "Couldn’t add \(role.title) footage to Combined."
            }
        }
    }

    private static let size = CGSize(width: 1280, height: 720)
    private static let scale: CMTimeScale = 600

    private struct Source {
        // AVAssetTrack holds a weak reference to its parent asset.
        let asset: AVURLAsset
        let video: AVAssetTrack
        let videoRange: CMTimeRange
        let audio: AVAssetTrack?
        let audioRange: CMTimeRange?
        let size: CGSize
        let transform: CGAffineTransform
    }

    static func render(
        sessionID: String, database: DatabaseManagerProtocol, storage: StorageServiceProtocol
    ) async throws {
        guard let session = try await database.fetchSession(id: sessionID),
              session.usesDualCamera == true, session.status == "completed" else { return }
        _ = try await storage.renderTripVideoOutput(sessionID: sessionID, role: .combined) { url in
            let chunks = try await database.fetchVideoChunks(sessionId: sessionID, role: nil)
            let available = try await storage.availableBytes()
            let originalBytes = chunks.reduce(into: Int64(0)) { $0 += $1.fileSizeBytes }
            guard available > originalBytes else { throw RenderError.insufficientSpace }
            return try await export(chunks: chunks, to: url)
        }
    }

    static func export(chunks: [VideoChunk], to url: URL) async throws -> [TripVideoOutput.RecordedSpan] {
        var sources: [String: Source] = [:]
        defer { withExtendedLifetime(sources) {} }
        for chunk in chunks where chunk.role == .rear || chunk.role == .front {
            try Task.checkCancellation()
            guard let resolved = MediaPathResolver.resolveChunkURL(for: chunk),
                  let source = try? await loadSource(resolved) else { continue }
            sources[chunk.id] = source
        }

        let coverage = CombinedVideoCoverage(chunks: chunks.filter { sources[$0.id] != nil })
        guard !coverage.sections.isEmpty else { throw RenderError.noFootage }
        let composition = AVMutableComposition()
        guard let rearTrack = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
              let frontTrack = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
              let audioTrack = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
        else { throw RenderError.cannotCreateTracks }

        let full = CGRect(origin: .zero, size: size)
        let inset = CGRect(x: 924, y: 24, width: 332, height: 187)
        var current = CMTime.zero
        var instructions: [CombinedVideoInstruction] = []
        var spans: [TripVideoOutput.RecordedSpan] = []
        for section in coverage.sections {
            try Task.checkCancellation()
            let duration = time(section.range.upperBound.timeIntervalSince(section.range.lowerBound))
            guard duration > .zero else { continue }
            let range = CMTimeRange(start: current, duration: duration)
            let rear = section.rear.flatMap { chunk in sources[chunk.id].map { (chunk, $0) } }
            let front = section.front.flatMap { chunk in sources[chunk.id].map { (chunk, $0) } }
            var layers: [CombinedVideoInstruction.Layer] = []
            if let (chunk, source) = front {
                let selected = sourceRange(section.range, in: chunk, videoRange: source.videoRange)
                try insertVideo(source, role: .front, selected: selected, output: range, track: frontTrack)
                layers.append(.init(trackID: frontTrack.trackID, transform: transform(source, into: rear == nil ? full : inset)))
            }
            if let (chunk, source) = rear {
                let selected = sourceRange(section.range, in: chunk, videoRange: source.videoRange)
                try insertVideo(source, role: .rear, selected: selected, output: range, track: rearTrack)
                layers.append(.init(trackID: rearTrack.trackID, transform: transform(source, into: full)))
            }
            if let (chunk, source) = rear?.1.audio != nil ? rear : front {
                do {
                    try addAudio(source, chunk: chunk, recorded: section.range, output: range, to: audioTrack)
                } catch {
                    throw RenderError.insertionFailed(chunk.role, error)
                }
            }
            instructions.append(CombinedVideoInstruction(
                range: range, layers: layers, missingRole: rear == nil ? .rear : (front == nil ? .front : nil)
            ))
            spans.append(.init(
                start: section.range.lowerBound, end: section.range.upperBound,
                chunkIDs: [section.rear?.id, section.front?.id].compactMap { $0 }
            ))
            current = range.end
        }
        guard current > .zero else { throw RenderError.noFootage }
        if rearTrack.segments.isEmpty { composition.removeTrack(rearTrack) }
        if frontTrack.segments.isEmpty { composition.removeTrack(frontTrack) }
        if audioTrack.segments.isEmpty { composition.removeTrack(audioTrack) }

        let videoComposition = makeVideoComposition(instructions: instructions)
        let movieRange = CMTimeRange(start: .zero, duration: current)
        let tracks = try await composition.load(.tracks)
        let assetDuration = try await composition.load(.duration)
        guard videoComposition.isValid(for: tracks, assetDuration: assetDuration, timeRange: movieRange, validationDelegate: nil)
        else { throw RenderError.invalidLayout }
        guard let exporter = AVAssetExportSession(asset: composition, presetName: AVAssetExportPreset1280x720)
        else { throw RenderError.exportUnavailable }
        exporter.videoComposition = videoComposition
        exporter.timeRange = movieRange
        do {
            try await exporter.export(to: url, as: .mp4)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw RenderError.encodingFailed(error)
        }
        return spans
    }

    private static func loadSource(_ url: URL) async throws -> Source {
        let asset = AVURLAsset(url: url)
        guard try await asset.load(.isPlayable),
              let video = try await asset.loadTracks(withMediaType: .video).first
        else { throw RenderError.noFootage }
        let videoRange = try await video.load(.timeRange)
        let size = try await video.load(.naturalSize)
        guard videoRange.duration.seconds.isFinite, videoRange.duration > .zero, size.width > 0, size.height > 0
        else { throw RenderError.noFootage }
        let audio = (try? await asset.loadTracks(withMediaType: .audio))?.first
        let audioRange = try? await audio?.load(.timeRange)
        return try await Source(
            asset: asset, video: video, videoRange: videoRange, audio: audio, audioRange: audioRange,
            size: size, transform: video.load(.preferredTransform)
        )
    }

    private static func sourceRange(
        _ section: Range<Date>, in chunk: VideoChunk, videoRange: CMTimeRange
    ) -> CMTimeRange {
        let span = chunk.endTime.timeIntervalSince(chunk.startTime)
        let first = section.lowerBound.timeIntervalSince(chunk.startTime) / span
        let last = section.upperBound.timeIntervalSince(chunk.startTime) / span
        let start = videoRange.start + CMTimeMultiplyByFloat64(videoRange.duration, multiplier: first)
        let end = videoRange.start + CMTimeMultiplyByFloat64(videoRange.duration, multiplier: last)
        return .init(start: start, end: end)
    }

    private static func insertVideo(
        _ source: Source, role: TripVideoRole, selected: CMTimeRange, output: CMTimeRange,
        track: AVMutableCompositionTrack
    ) throws {
        do {
            try track.insertTimeRange(selected, of: source.video, at: output.start)
        } catch {
            throw RenderError.insertionFailed(role, error)
        }
        track.scaleTimeRange(.init(start: output.start, duration: selected.duration), toDuration: output.duration)
    }

    private static func addAudio(
        _ source: Source, chunk: VideoChunk, recorded: Range<Date>, output: CMTimeRange, to track: AVMutableCompositionTrack
    ) throws {
        guard let audio = source.audio, let audioRange = source.audioRange else { return }
        let video = sourceRange(recorded, in: chunk, videoRange: source.videoRange)
        let selected = CMTimeRangeGetIntersection(audioRange, otherRange: video)
        guard selected.duration > .zero else { return }
        let factor = output.duration.seconds / video.duration.seconds
        let target = output.start + time((selected.start - video.start).seconds * factor)
        try track.insertTimeRange(selected, of: audio, at: target)
        track.scaleTimeRange(
            .init(start: target, duration: selected.duration),
            toDuration: time(selected.duration.seconds * factor)
        )
    }

    private static func transform(_ source: Source, into rectangle: CGRect) -> CGAffineTransform {
        let bounds = CGRect(origin: .zero, size: source.size).applying(source.transform)
        let factor = min(rectangle.width / bounds.width, rectangle.height / bounds.height)
        // AV track transforms use top-left video coordinates. Core Image renders from the bottom left.
        let sourceFlip = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: source.size.height)
        let destinationFlip = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: size.height)
        return sourceFlip
            .concatenating(source.transform)
            .concatenating(CGAffineTransform(translationX: -bounds.minX, y: -bounds.minY))
            .concatenating(CGAffineTransform(scaleX: factor, y: factor))
            .concatenating(CGAffineTransform(
                translationX: rectangle.midX - bounds.width * factor / 2,
                y: rectangle.midY - bounds.height * factor / 2
            ))
            .concatenating(destinationFlip)
    }

    private static func makeVideoComposition(instructions: [CombinedVideoInstruction]) -> AVVideoComposition {
        if #available(iOS 26, *) {
            return AVVideoComposition(configuration: .init(
                animationTool: nil, colorPrimaries: nil, colorTransferFunction: nil,
                colorYCbCrMatrix: nil, customVideoCompositorClass: CombinedVideoCompositor.self,
                frameDuration: CMTime(value: 1, timescale: 24), instructions: instructions,
                outputBufferDescription: nil, perFrameHDRDisplayMetadataPolicy: .propagate,
                renderScale: 1, renderSize: size, sourceSampleDataTrackIDs: [],
                sourceTrackIDForFrameTiming: kCMPersistentTrackID_Invalid, spatialVideoConfigurations: []
            ))
        } else {
            return legacyComposition(instructions: instructions)
        }
    }

    @available(iOS, introduced: 18, obsoleted: 26)
    private static func legacyComposition(instructions: [CombinedVideoInstruction]) -> AVVideoComposition {
        let composition = AVMutableVideoComposition()
        composition.renderSize = size
        composition.frameDuration = CMTime(value: 1, timescale: 24)
        composition.customVideoCompositorClass = CombinedVideoCompositor.self
        composition.instructions = instructions
        return composition
    }

    private static func time(_ seconds: Double) -> CMTime {
        CMTime(seconds: seconds, preferredTimescale: scale)
    }
}
