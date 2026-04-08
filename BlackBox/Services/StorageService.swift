import Foundation

@MainActor
final class StorageService: StorageServiceProtocol {

    enum StorageError: Error {
        case failedToResolveDocumentsDirectory
        case invalidAverageByteRate
        case failedToReadVolumeCapacity
    }

    func createSessionDirectories(sessionId: String) async throws -> SessionDirectories {
        return try await runFileIO {
            let fileManager = FileManager.default
            let root = try Self.storageRootURL(fileManager: fileManager)
            try Self.ensureBaseLayoutExists(fileManager: fileManager, root: root)

            let sessionRoot = root
                .appending(path: "sessions", directoryHint: .isDirectory)
                .appending(path: sessionId, directoryHint: .isDirectory)
            let chunks = sessionRoot
                .appending(path: "chunks", directoryHint: .isDirectory)

            try fileManager.createDirectory(at: chunks, withIntermediateDirectories: true, attributes: nil)
            return SessionDirectories(sessionRoot: sessionRoot, chunks: chunks)
        }
    }

    func totalUsedBytes() async throws -> Int64 {
        return try await runFileIO {
            let fileManager = FileManager.default
            let root = try Self.storageRootURL(fileManager: fileManager)
            guard fileManager.fileExists(atPath: root.path) else { return 0 }

            let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey]
            guard let enumerator = fileManager.enumerator(
                at: root,
                includingPropertiesForKeys: Array(keys),
                options: [.skipsHiddenFiles]
            ) else {
                return 0
            }

            var total: Int64 = 0
            for case let fileURL as URL in enumerator {
                let values = try fileURL.resourceValues(forKeys: keys)
                guard values.isRegularFile == true else { continue }
                total += Int64(values.fileSize ?? 0)
            }

            return total
        }
    }

    func availableBytes() async throws -> Int64 {
        return try await runFileIO {
            let fileManager = FileManager.default
            let root = try Self.storageRootURL(fileManager: fileManager)
            let values = try root.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            guard let available = values.volumeAvailableCapacityForImportantUsage else {
                throw StorageError.failedToReadVolumeCapacity
            }
            return available
        }
    }

    func estimateRemainingRecordingSeconds(averageBytesPerSecond: Int64) async throws -> Int {
        guard averageBytesPerSecond > 0 else { throw StorageError.invalidAverageByteRate }
        let available = try await availableBytes()
        if available <= 0 { return 0 }

        let seconds = Int64(available / averageBytesPerSecond)
        return max(Int(seconds), 0)
    }

    func enforceStorageCap(capBytes: Int64) async throws {
        guard capBytes > 0 else { return }

        return try await runFileIO {
            let fileManager = FileManager.default
            let root = try Self.storageRootURL(fileManager: fileManager)
            try Self.ensureBaseLayoutExists(fileManager: fileManager, root: root)

            func currentUsedBytes() throws -> Int64 {
                let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey]
                guard let enumerator = fileManager.enumerator(
                    at: root,
                    includingPropertiesForKeys: Array(keys),
                    options: [.skipsHiddenFiles]
                ) else {
                    return 0
                }

                var total: Int64 = 0
                for case let fileURL as URL in enumerator {
                    let values = try fileURL.resourceValues(forKeys: keys)
                    guard values.isRegularFile == true else { continue }
                    total += Int64(values.fileSize ?? 0)
                }
                return total
            }

            func sessionDirectoriesSortedOldestFirst() throws -> [URL] {
                let sessionsDir = root.appending(path: "sessions", directoryHint: .isDirectory)
                let contents = try fileManager.contentsOfDirectory(
                    at: sessionsDir,
                    includingPropertiesForKeys: [.contentModificationDateKey],
                    options: [.skipsHiddenFiles]
                )

                return contents.sorted { a, b in
                    let aDate = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                    let bDate = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                    return aDate < bDate
                }
            }

            var used = try currentUsedBytes()
            if used <= capBytes { return }

            for sessionDir in try sessionDirectoriesSortedOldestFirst() {
                try fileManager.removeItem(at: sessionDir)
                used = try currentUsedBytes()
                if used <= capBytes { break }
            }
        }
    }

    func deleteSessionData(sessionId: String) async throws {
        return try await runFileIO {
            let fileManager = FileManager.default
            let root = try Self.storageRootURL(fileManager: fileManager)
            let sessionDir = root
                .appending(path: "sessions", directoryHint: .isDirectory)
                .appending(path: sessionId, directoryHint: .isDirectory)

            guard fileManager.fileExists(atPath: sessionDir.path) else { return }
            try fileManager.removeItem(at: sessionDir)
        }
    }

    func deleteClipData(clipId: String) async throws {
        return try await runFileIO {
            let fileManager = FileManager.default
            let root = try Self.storageRootURL(fileManager: fileManager)
            let clipsDir = root.appending(path: "clips", directoryHint: .isDirectory)
            let clipURL = clipsDir.appending(path: clipId)
            let thumbnailsDir = root.appending(path: "thumbnails", directoryHint: .isDirectory)
            let thumbnailURL = thumbnailsDir.appending(path: "\(clipId).jpg")

            guard fileManager.fileExists(atPath: clipURL.path) else { return }
            try fileManager.removeItem(at: clipURL)

            if fileManager.fileExists(atPath: thumbnailURL.path) {
                try fileManager.removeItem(at: thumbnailURL)
            }
        }
    }

    func fetchThumbnailData(clipId: String) async throws -> Data? {
        try await runFileIO {
            let fileManager = FileManager.default
            let root = try Self.storageRootURL(fileManager: fileManager)
            let thumbnailURL = root
                .appending(path: "thumbnails", directoryHint: .isDirectory)
                .appending(path: "\(clipId).jpg")

            guard fileManager.fileExists(atPath: thumbnailURL.path) else { return nil }
            return try Data(contentsOf: thumbnailURL)
        }
    }

    func saveThumbnailData(_ data: Data, clipId: String) async throws {
        try await runFileIO {
            let fileManager = FileManager.default
            let root = try Self.storageRootURL(fileManager: fileManager)
            try Self.ensureBaseLayoutExists(fileManager: fileManager, root: root)

            let thumbnailURL = root
                .appending(path: "thumbnails", directoryHint: .isDirectory)
                .appending(path: "\(clipId).jpg")
            try data.write(to: thumbnailURL, options: .atomic)
        }
    }
}

private extension StorageService {
    nonisolated static func storageRootURL(fileManager: FileManager) throws -> URL {
        guard let documents = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first else {
            throw StorageError.failedToResolveDocumentsDirectory
        }
        return documents.appending(path: "BlackBox", directoryHint: .isDirectory)
    }

    nonisolated static func ensureBaseLayoutExists(fileManager: FileManager, root: URL) throws {
        try fileManager.createDirectory(at: root, withIntermediateDirectories: true, attributes: nil)
        try fileManager.createDirectory(at: root.appending(path: "sessions", directoryHint: .isDirectory), withIntermediateDirectories: true, attributes: nil)
        try fileManager.createDirectory(at: root.appending(path: "clips", directoryHint: .isDirectory), withIntermediateDirectories: true, attributes: nil)
        try fileManager.createDirectory(at: root.appending(path: "thumbnails", directoryHint: .isDirectory), withIntermediateDirectories: true, attributes: nil)
    }
}

private func runFileIO<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
    try await withCheckedThrowingContinuation { continuation in
        DispatchQueue.global(qos: .utility).async {
            do {
                let value = try work()
                continuation.resume(returning: value)
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }
}
