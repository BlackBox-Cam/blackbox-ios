internal import AVFoundation
import Foundation

final class VideoEditorService {
    struct ExportedVideoMetadata: Sendable {
        let codec: String
        let resolution: String
    }

    enum VideoEditorError: Error {
        case missingExportSession
        case failedToResolveDocumentsDirectory
    }

    func exportTrimmedClip(
        composition: AVMutableComposition,
        timeRange: CMTimeRange,
        clipId: String,
        destination: URL? = nil,
        progressHandler: @escaping @Sendable (Double) async -> Void
    ) async throws -> URL {
        let outputURL = try destination ?? clipOutputURL(for: clipId)
        try FileManager.default.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try removeExistingFileIfNeeded(at: outputURL)
        await progressHandler(0)

        do {
            try await export(
                composition: composition,
                timeRange: timeRange,
                outputURL: outputURL,
                presetName: AVAssetExportPresetPassthrough,
                progressRange: 0...0.49,
                progressHandler: progressHandler
            )
        } catch {
            try Task.checkCancellation()
            try removeExistingFileIfNeeded(at: outputURL)
            try await export(
                composition: composition,
                timeRange: timeRange,
                outputURL: outputURL,
                presetName: AVAssetExportPresetHighestQuality,
                progressRange: 0.5...1,
                progressHandler: progressHandler
            )
        }

        await progressHandler(1)
        return outputURL
    }

    func exportedVideoMetadata(at url: URL) async throws -> ExportedVideoMetadata {
        let asset = AVURLAsset(url: url)
        guard let videoTrack = try await asset.loadTracks(withMediaType: .video).first else {
            return ExportedVideoMetadata(codec: "unknown", resolution: "unknown")
        }

        let naturalSize = try await videoTrack.load(.naturalSize)
        let preferredTransform = try await videoTrack.load(.preferredTransform)
        let formatDescriptions = try await videoTrack.load(.formatDescriptions)

        let presentationSize = naturalSize.applying(preferredTransform)
        let width = max(Int(abs(presentationSize.width.rounded())), 0)
        let height = max(Int(abs(presentationSize.height.rounded())), 0)
        let resolution = width > 0 && height > 0 ? "\(width)x\(height)" : "unknown"

        let codec: String
        if let formatDescription = formatDescriptions.first {
            let codecType = CMFormatDescriptionGetMediaSubType(formatDescription)
            codec = codecName(for: codecType)
        } else {
            codec = "unknown"
        }

        return ExportedVideoMetadata(codec: codec, resolution: resolution)
    }

    func exportMergedClip(
        inputURLs: [URL],
        clipId: String,
        requiresReencode: Bool,
        progressHandler: @escaping @Sendable (Double) async -> Void
    ) async throws -> URL {
        let outputURL = try clipOutputURL(for: clipId)
        try await exportMergedFile(
            inputURLs: inputURLs,
            outputURL: outputURL,
            requiresReencode: requiresReencode,
            progressHandler: progressHandler
        )
        return outputURL
    }

    func exportMergedFile(
        inputURLs: [URL],
        outputURL: URL,
        requiresReencode: Bool,
        progressHandler: @escaping @Sendable (Double) async -> Void
    ) async throws {
        try removeExistingFileIfNeeded(at: outputURL)

        let composition = try await VideoCompositionBuilder.build(from: inputURLs)
        await progressHandler(0)

        try await export(
            composition: composition,
            timeRange: CMTimeRange(start: .zero, duration: composition.duration),
            outputURL: outputURL,
            presetName: requiresReencode ? AVAssetExportPresetHighestQuality : AVAssetExportPresetPassthrough,
            progressRange: 0...1,
            progressHandler: progressHandler
        )

        try applyExportProtection(to: outputURL)
        await progressHandler(1)
    }

    /// Saves a ready-made composition (the merge flow's joined parts) as a new clip file.
    /// Joins without converting when every part has the same format; if that fails (a cut
    /// that falls between key frames, for example) it converts at the highest quality.
    /// Cancelling the task stops the export and removes the partial file.
    func exportComposition(
        _ composition: AVMutableComposition,
        clipId: String,
        requiresReencode: Bool,
        progressHandler: @escaping @Sendable (Double) async -> Void
    ) async throws -> URL {
        let outputURL = try clipOutputURL(for: clipId)
        try removeExistingFileIfNeeded(at: outputURL)
        await progressHandler(0)

        let fullRange = CMTimeRange(start: .zero, duration: composition.duration)

        if requiresReencode {
            try await export(
                composition: composition,
                timeRange: fullRange,
                outputURL: outputURL,
                presetName: AVAssetExportPresetHighestQuality,
                progressRange: 0...1,
                progressHandler: progressHandler
            )
        } else {
            do {
                try await export(
                    composition: composition,
                    timeRange: fullRange,
                    outputURL: outputURL,
                    presetName: AVAssetExportPresetPassthrough,
                    progressRange: 0...1,
                    progressHandler: progressHandler
                )
            } catch {
                try Task.checkCancellation()
                try removeExistingFileIfNeeded(at: outputURL)
                await progressHandler(0)
                try await export(
                    composition: composition,
                    timeRange: fullRange,
                    outputURL: outputURL,
                    presetName: AVAssetExportPresetHighestQuality,
                    progressRange: 0...1,
                    progressHandler: progressHandler
                )
            }
        }

        if Task.isCancelled {
            try? removeExistingFileIfNeeded(at: outputURL)
            throw CancellationError()
        }
        try applyExportProtection(to: outputURL)
        await progressHandler(1)
        return outputURL
    }

    private func clipOutputURL(for clipId: String) throws -> URL {
        let fileManager = FileManager.default
        guard let documentsDirectory = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first else {
            throw VideoEditorError.failedToResolveDocumentsDirectory
        }

        let clipsDirectory = documentsDirectory
            .appending(path: "BlackBox", directoryHint: .isDirectory)
            .appending(path: "clips", directoryHint: .isDirectory)

        try fileManager.createDirectory(at: clipsDirectory, withIntermediateDirectories: true)
        return clipsDirectory.appending(path: "\(clipId).mp4")
    }

    private func removeExistingFileIfNeeded(at url: URL) throws {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: url.path()) else { return }
        try fileManager.removeItem(at: url)
    }

    private func codecName(for codecType: FourCharCode) -> String {
        switch codecType {
        case kCMVideoCodecType_HEVC:
            return "hevc"
        case kCMVideoCodecType_H264:
            return "h264"
        case kCMVideoCodecType_AppleProRes422:
            return "prores422"
        case kCMVideoCodecType_AppleProRes4444:
            return "prores4444"
        default:
            return String(codecType, radix: 16)
        }
    }

    private func export(
        composition: AVMutableComposition,
        timeRange: CMTimeRange,
        outputURL: URL,
        presetName: String,
        progressRange: ClosedRange<Double>,
        progressHandler: @escaping @Sendable (Double) async -> Void
    ) async throws {
        guard let exportSession = AVAssetExportSession(asset: composition, presetName: presetName) else {
            throw VideoEditorError.missingExportSession
        }

        exportSession.outputURL = outputURL
        exportSession.outputFileType = .mp4
        exportSession.timeRange = timeRange
        exportSession.shouldOptimizeForNetworkUse = false

        let progressTask = Task {
            for await state in exportSession.states(updateInterval: 0.2) {
                switch state {
                case .exporting(let progress):
                    let progressValue = progressRange.lowerBound + progress.fractionCompleted * (progressRange.upperBound - progressRange.lowerBound)
                    await progressHandler(progressValue)
                case .pending, .waiting:
                    await progressHandler(progressRange.lowerBound)
                @unknown default:
                    break
                }
            }
        }

        defer { progressTask.cancel() }
        do {
            try await exportSession.export(to: outputURL, as: .mp4)
        } catch {
            try? removeExistingFileIfNeeded(at: outputURL)
            throw error
        }
    }

    private func applyExportProtection(to url: URL) throws {
        try (url as NSURL).setResourceValue(
            URLFileProtection.none,
            forKey: .fileProtectionKey
        )
    }
}
