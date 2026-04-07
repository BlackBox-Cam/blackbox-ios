import AVFoundation
import Foundation

final class VideoEditorService {
    enum VideoEditorError: Error {
        case missingExportSession
        case exportFailed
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

        guard let exportSession = AVAssetExportSession(
            asset: composition,
            presetName: AVAssetExportPresetPassthrough
        ) else {
            throw VideoEditorError.missingExportSession
        }

        exportSession.outputURL = outputURL
        exportSession.outputFileType = .mp4
        exportSession.timeRange = timeRange
        exportSession.shouldOptimizeForNetworkUse = false

        await progressHandler(0)
        try await exportSession.export(to: outputURL, as: .mp4)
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
}
