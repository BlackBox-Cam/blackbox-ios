import AVFoundation
import Foundation

final class VideoEditorService {
    enum VideoEditorError: Error {
        case missingExportSession
        case failedToResolveDocumentsDirectory
    }

    func exportTrimmedClip(
        composition: AVMutableComposition,
        timeRange: CMTimeRange,
        clipId: String,
        progressHandler: @escaping @Sendable (Double) async -> Void
    ) async throws -> URL {
        let outputURL = try clipOutputURL(for: clipId)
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

    func exportMergedClip(
        inputURLs: [URL],
        clipId: String,
        requiresReencode: Bool,
        progressHandler: @escaping @Sendable (Double) async -> Void
    ) async throws -> URL {
        let outputURL = try clipOutputURL(for: clipId)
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
        try await exportSession.export(to: outputURL, as: .mp4)
    }
}
