internal import AVFoundation
import Foundation

/// Finds the video files behind a drive or clip and measures them, so parts can be trimmed
/// and joined exactly.
enum MergeMediaResolver {
    enum ResolveError: LocalizedError {
        case driveFilesMissing(String)
        case clipFileMissing(String)

        var errorDescription: String? {
            switch self {
            case .driveFilesMissing(let title):
                "The video for the drive from \(title) is no longer on this phone."
            case .clipFileMissing(let title):
                "The clip from \(title) is no longer on this phone."
            }
        }
    }

    static func resolve(_ source: MergeSource, database: DatabaseManagerProtocol) async throws -> MergeMedia {
        switch source.kind {
        case .drive:
            let chunks = try await database.fetchVideoChunks(sessionId: source.recordId)
                .sorted { $0.startTime < $1.startTime }
            var files: [MergeMedia.File] = []
            var totalBytes: Int64 = 0

            for chunk in chunks {
                guard let url = MediaPathResolver.resolveChunkURL(for: chunk) else { continue }
                let duration = try await durationSeconds(of: url)
                guard duration > 0 else { continue }
                files.append(
                    MergeMedia.File(
                        url: url,
                        durationSeconds: duration,
                        chunkId: chunk.id,
                        format: "\(chunk.codec) \(chunk.resolution)"
                    )
                )
                totalBytes += chunk.fileSizeBytes
            }

            guard !files.isEmpty else { throw ResolveError.driveFilesMissing(source.title) }
            return MergeMedia(files: files, totalBytes: totalBytes)

        case .clip:
            guard let path = source.clipFilePath,
                  let url = MediaPathResolver.resolveClipURL(from: URL(fileURLWithPath: path))
            else {
                throw ResolveError.clipFileMissing(source.title)
            }

            let duration = try await durationSeconds(of: url)
            guard duration > 0 else { throw ResolveError.clipFileMissing(source.title) }

            let metadata = try await VideoEditorService().exportedVideoMetadata(at: url)
            return MergeMedia(
                files: [
                    MergeMedia.File(
                        url: url,
                        durationSeconds: duration,
                        chunkId: nil,
                        format: "\(metadata.codec) \(metadata.resolution)"
                    )
                ],
                totalBytes: source.fileSizeBytes
            )
        }
    }

    private static func durationSeconds(of url: URL) async throws -> Double {
        let duration = try await AVURLAsset(url: url).load(.duration)
        let seconds = CMTimeGetSeconds(duration)
        return seconds.isFinite ? max(seconds, 0) : 0
    }
}
