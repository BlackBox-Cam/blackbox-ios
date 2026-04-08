import Foundation

enum MediaPathResolver {
    nonisolated static func resolveChunkURL(for chunk: VideoChunk) -> URL? {
        let persistedURL = URL(fileURLWithPath: chunk.filePath)
        if FileManager.default.fileExists(atPath: persistedURL.path) {
            return persistedURL
        }

        let fileName = persistedURL.lastPathComponent
        let sessionChunksURL = URL.documentsDirectory
            .appending(path: "BlackBox", directoryHint: .isDirectory)
            .appending(path: "sessions", directoryHint: .isDirectory)
            .appending(path: chunk.sessionId, directoryHint: .isDirectory)
            .appending(path: "chunks", directoryHint: .isDirectory)
            .appending(path: fileName, directoryHint: .notDirectory)

        if FileManager.default.fileExists(atPath: sessionChunksURL.path) {
            return sessionChunksURL
        }

        let recordingsFallbackURL = URL.documentsDirectory
            .appending(path: "Recordings", directoryHint: .isDirectory)
            .appending(path: fileName, directoryHint: .notDirectory)

        if FileManager.default.fileExists(atPath: recordingsFallbackURL.path) {
            return recordingsFallbackURL
        }

        return nil
    }

    nonisolated static func resolveClipURL(for clip: EditedClip) -> URL? {
        resolveClipURL(from: URL(fileURLWithPath: clip.filePath))
    }

    nonisolated static func resolveClipURL(from persistedURL: URL) -> URL? {
        if FileManager.default.fileExists(atPath: persistedURL.path) {
            return persistedURL
        }

        let clipsURL = URL.documentsDirectory
            .appending(path: "BlackBox", directoryHint: .isDirectory)
            .appending(path: "clips", directoryHint: .isDirectory)
            .appending(path: persistedURL.lastPathComponent, directoryHint: .notDirectory)

        if FileManager.default.fileExists(atPath: clipsURL.path) {
            return clipsURL
        }

        return nil
    }

    nonisolated static func resolveChunkURLs(for chunks: [VideoChunk]) -> [URL] {
        chunks.compactMap(resolveChunkURL)
    }

    nonisolated static func resolveClipURLs(for clips: [EditedClip]) -> [URL] {
        clips.compactMap(resolveClipURL)
    }
}
