import Foundation

@MainActor
final class StorageService: StorageServiceProtocol {
    private let database: DatabaseManagerProtocol

    enum StorageError: Error {
        case failedToResolveDocumentsDirectory
        case invalidAverageByteRate
        case failedToReadVolumeCapacity
    }

    init(database: DatabaseManagerProtocol) {
        self.database = database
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
            return try Self.directorySize(at: root, fileManager: fileManager)
        }
    }

    func storageBreakdown() async throws -> StorageBreakdown {
        try await runFileIO {
            let fileManager = FileManager.default
            let root = try Self.storageRootURL(fileManager: fileManager)
            return StorageBreakdown(
                totalBytes: try Self.directorySize(at: root, fileManager: fileManager),
                drivesBytes: try Self.directorySize(
                    at: root.appending(path: "sessions", directoryHint: .isDirectory),
                    fileManager: fileManager
                ),
                clipsBytes: try Self.directorySize(
                    at: root.appending(path: "clips", directoryHint: .isDirectory),
                    fileManager: fileManager
                )
            )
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

    func recordingStorageCapacity() async throws -> RecordingStorageCapacity {
        let capacity = RecordingStorageCapacity(availableBytes: try await availableBytes())
        let defaults = UserDefaults.standard
        let selected = defaults.object(forKey: "storageCapGB") as? Int ?? 20
        let adjusted = capacity.adjustedCapGB(selected)
        if adjusted != selected { defaults.set(adjusted, forKey: "storageCapGB") }
        return capacity
    }

    func remainingManagedBytes() async throws -> Int64 {
        let usedBytes = try await totalUsedBytes()
        let capacity = try await recordingStorageCapacity()
        let cap = UserDefaults.standard.object(forKey: "storageCapGB") as? Int ?? 20
        return capacity.remainingBytes(capGB: cap, usedBytes: usedBytes)
    }

    func storageWarningState() async throws -> StorageWarningState {
        let remainingBytes = try await remainingManagedBytes()

        if remainingBytes < StorageWarningState.criticalThresholdBytes {
            return .critical(remainingBytes: remainingBytes)
        }

        if remainingBytes < StorageWarningState.warningThresholdBytes {
            return .warning(remainingBytes: remainingBytes)
        }

        return .ok
    }

    func estimateRemainingRecordingSeconds(averageBytesPerSecond: Int64) async throws -> Int {
        guard averageBytesPerSecond > 0 else { throw StorageError.invalidAverageByteRate }
        let available = try await remainingManagedBytes()
        return Int(available / averageBytesPerSecond)
    }

    func enforceStorageCapIfNeeded(excludingSessionIDs: Set<String> = []) async {
        guard UserDefaults.standard.bool(forKey: "autoCleanup") else { return }

        let defaults = UserDefaults.standard
        let capValue = defaults.integer(forKey: "storageCapGB")
        if defaults.object(forKey: "storageCapGB") != nil, capValue == 0 {
            return
        }

        let resolvedCapGB = defaults.object(forKey: "storageCapGB") == nil ? 20 : capValue
        guard resolvedCapGB > 0 else { return }

        let cleanupPolicy = defaults.string(forKey: "cleanupPolicy") ?? CleanupPolicy.deleteLargestEditedClipsFirst.rawValue
        let capBytes = Int64(resolvedCapGB) * 1_073_741_824

        do {
            switch cleanupPolicy {
            case CleanupPolicy.off.rawValue:
                return
            case CleanupPolicy.deleteOldestSessionsFirst.rawValue:
                try await enforceStorageCap(capBytes: capBytes, excludingSessionIDs: excludingSessionIDs)
            case CleanupPolicy.deleteOldestEditedClipsFirst.rawValue:
                try await enforceEditedClipCap(capBytes: capBytes, sortOrder: .oldestFirst)
            case CleanupPolicy.deleteLargestEditedClipsFirst.rawValue:
                fallthrough
            default:
                try await enforceEditedClipCap(capBytes: capBytes, sortOrder: .largestFirst)
            }
        } catch {
            return
        }
    }

    func freeUpSpaceNow(excludingSessionIDs: Set<String>) async throws -> StorageWarningState {
        let usedBytes = try await totalUsedBytes()
        let remainingBytes = try await remainingManagedBytes()
        let bytesToFree = StorageWarningState.warningThresholdBytes - remainingBytes
        guard bytesToFree > 0 else { return try await storageWarningState() }

        // Shrinking BlackBox's own use frees the same space under a limit or on the phone.
        let targetBytes = max(usedBytes - bytesToFree, 1)
        let cleanupPolicy = UserDefaults.standard.string(forKey: "cleanupPolicy")
            ?? CleanupPolicy.deleteLargestEditedClipsFirst.rawValue

        switch cleanupPolicy {
        case CleanupPolicy.off.rawValue:
            break
        case CleanupPolicy.deleteOldestSessionsFirst.rawValue:
            try await enforceStorageCap(capBytes: targetBytes, excludingSessionIDs: excludingSessionIDs)
        case CleanupPolicy.deleteOldestEditedClipsFirst.rawValue:
            try await enforceEditedClipCap(capBytes: targetBytes, sortOrder: .oldestFirst)
        default:
            try await enforceEditedClipCap(capBytes: targetBytes, sortOrder: .largestFirst)
        }

        return try await storageWarningState()
    }

    func enforceStorageCap(capBytes: Int64) async throws {
        try await enforceStorageCap(capBytes: capBytes, excludingSessionIDs: [])
    }

    private func enforceStorageCap(capBytes: Int64, excludingSessionIDs: Set<String>) async throws {
        guard capBytes > 0 else { return }
        while try await totalUsedBytes() > capBytes {
            let sessions = try await database.fetchAllSessions()
                .filter { $0.recordingMode == .video && !excludingSessionIDs.contains($0.id) }

            guard let oldestSession = sessions.last else { return }
            try await deleteSessionData(sessionId: oldestSession.id)
            try await database.deleteSession(id: oldestSession.id)
        }
    }

    private func enforceEditedClipCap(capBytes: Int64, sortOrder: EditedClipSortOrder) async throws {
        guard capBytes > 0 else { return }

        while try await totalUsedBytes() > capBytes {
            let clips = try await database.fetchAllClips()
            let sortedClips = sortOrder.sorted(clips)
            guard let clipToDelete = sortedClips.first else { return }

            try await deleteClipData(clipId: clipToDelete.id, filePath: clipToDelete.filePath)
            try await database.deleteClip(id: clipToDelete.id)
        }
    }

    func deleteSessionData(sessionId: String) async throws {
        return try await runFileIO {
            let fileManager = FileManager.default
            let root = try Self.storageRootURL(fileManager: fileManager)
            let sessionDir = root
                .appending(path: "sessions", directoryHint: .isDirectory)
                .appending(path: sessionId, directoryHint: .isDirectory)

            let thumbnailURL = Self.sessionThumbnailURL(root: root, sessionId: sessionId)
            if fileManager.fileExists(atPath: thumbnailURL.path) {
                try fileManager.removeItem(at: thumbnailURL)
            }

            guard fileManager.fileExists(atPath: sessionDir.path) else { return }
            try fileManager.removeItem(at: sessionDir)
        }
    }

    func deleteClipData(clipId: String, filePath: String) async throws {
        return try await runFileIO {
            let fileManager = FileManager.default
            let root = try Self.storageRootURL(fileManager: fileManager)
            let persistedURL = URL(fileURLWithPath: filePath)
            let clipURL = MediaPathResolver.resolveClipURL(from: persistedURL) ?? persistedURL
            let thumbnailsDir = root.appending(path: "thumbnails", directoryHint: .isDirectory)
            let thumbnailURL = thumbnailsDir.appending(path: "\(clipId).jpg")

            if fileManager.fileExists(atPath: clipURL.path) {
                try fileManager.removeItem(at: clipURL)
            }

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

    func fetchSessionThumbnailData(sessionId: String) async throws -> Data? {
        try await runFileIO {
            let fileManager = FileManager.default
            let root = try Self.storageRootURL(fileManager: fileManager)
            let thumbnailURL = Self.sessionThumbnailURL(root: root, sessionId: sessionId)

            guard fileManager.fileExists(atPath: thumbnailURL.path) else { return nil }
            return try Data(contentsOf: thumbnailURL)
        }
    }

    func saveSessionThumbnailData(_ data: Data, sessionId: String) async throws {
        try await runFileIO {
            let fileManager = FileManager.default
            let root = try Self.storageRootURL(fileManager: fileManager)
            try Self.ensureBaseLayoutExists(fileManager: fileManager, root: root)
            try data.write(to: Self.sessionThumbnailURL(root: root, sessionId: sessionId), options: .atomic)
        }
    }

    /// Drive thumbnails sit beside clip thumbnails, prefixed so the two never collide.
    private nonisolated static func sessionThumbnailURL(root: URL, sessionId: String) -> URL {
        root
            .appending(path: "thumbnails", directoryHint: .isDirectory)
            .appending(path: "session-\(sessionId).jpg")
    }
}

private enum EditedClipSortOrder {
    case largestFirst
    case oldestFirst

    func sorted(_ clips: [EditedClip]) -> [EditedClip] {
        switch self {
        case .largestFirst:
            return clips.sorted {
                if $0.fileSizeBytes == $1.fileSizeBytes {
                    return $0.createdAt < $1.createdAt
                }
                return $0.fileSizeBytes > $1.fileSizeBytes
            }
        case .oldestFirst:
            return clips.sorted { $0.createdAt < $1.createdAt }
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

    /// Bytes in every file under `url`; 0 when the folder doesn't exist yet.
    nonisolated static func directorySize(at url: URL, fileManager: FileManager) throws -> Int64 {
        guard fileManager.fileExists(atPath: url.path) else { return 0 }

        let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey]
        guard let enumerator = fileManager.enumerator(
            at: url,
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
