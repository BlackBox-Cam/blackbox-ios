internal import AVFoundation
import Foundation
import OSLog

@MainActor
final class StorageService: StorageServiceProtocol {
    private let database: DatabaseManagerProtocol
    private let logger = Logger(subsystem: "blackbox", category: "trip-storage")
    private var tripDeletions: [String: Task<Void, Error>] = [:]
    private var clipPins: [String: Set<UUID>] = [:]
    private var clipWork: [String: [String: Task<EditedClip, Error>]] = [:]
    private var videoWork: [String: [UUID: Task<Void, Error>]] = [:]

    enum StorageError: Error {
        case failedToResolveDocumentsDirectory
        case invalidAverageByteRate
        case failedToReadVolumeCapacity
        case unplayableTripOutput
        case insufficientClipSpace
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
        let protectedClips = try await database.fetchAllClips().filter { $0.isProtected == true }
        return try await runFileIO {
            let fileManager = FileManager.default
            let root = try Self.storageRootURL(fileManager: fileManager)
            let protectedBytes = protectedClips.reduce(into: Int64(0)) { bytes, clip in
                guard let url = MediaPathResolver.resolveClipURL(for: clip) else { return }
                bytes += Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            }
            let sessions = try Self.sessionsUsage(
                at: root.appending(path: "sessions", directoryHint: .isDirectory), fileManager: fileManager
            )
            let clips = try Self.sessionsUsage(
                at: root.appending(path: "clips", directoryHint: .isDirectory), fileManager: fileManager
            )
            return StorageBreakdown(
                totalBytes: try Self.directorySize(at: root, fileManager: fileManager),
                drivesBytes: sessions.total,
                clipsBytes: max(0, clips.total - clips.pending),
                protectedClipBytes: protectedBytes,
                captureBytes: sessions.captures,
                pendingBytes: sessions.pending + clips.pending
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
                .filter { $0.recordingMode == .video && $0.status == "completed" &&
                    !excludingSessionIDs.contains($0.id) && videoWork[$0.id] == nil && clipWork[$0.id] == nil && clipPins[$0.id] == nil }

            guard let oldestSession = sessions.last else { return }
            try await deleteTrip(sessionID: oldestSession.id)
        }
    }

    private func enforceEditedClipCap(capBytes: Int64, sortOrder: EditedClipSortOrder) async throws {
        guard capBytes > 0 else { return }

        while try await totalUsedBytes() > capBytes {
            let clips = try await database.fetchAllClips().filter { $0.isProtected != true }
            let sortedClips = sortOrder.sorted(clips)
            guard let clipToDelete = sortedClips.first else { return }

            let root = try Self.storageRootURL(fileManager: .default)
            let file = MediaPathResolver.resolveClipURL(for: clipToDelete) ?? URL(fileURLWithPath: clipToDelete.filePath)
            let thumbnail = root.appending(path: "thumbnails/\(clipToDelete.id).jpg")
            try await database.autoDeleteClip(id: clipToDelete.id, file: file, thumbnail: thumbnail)
        }
    }

    func deleteTrip(sessionID: String) async throws {
        if let existing = tripDeletions[sessionID] {
            return try await existing.value
        }

        let deletion = Task { [weak self] in
            guard let self else { throw CancellationError() }
            try await database.beginTripDeletion(id: sessionID)
            if let work = videoWork[sessionID] {
                for task in work.values { task.cancel() }
                for task in work.values { _ = await task.result }
            }
            if let work = clipWork[sessionID] {
                for task in work.values { task.cancel() }
                for task in work.values { _ = await task.result }
            }
            try await deleteSessionData(sessionId: sessionID)
            try await database.deleteSession(id: sessionID)
        }
        tripDeletions[sessionID] = deletion
        defer { tripDeletions[sessionID] = nil }
        try await deletion.value
    }

    deinit {
        for deletion in tripDeletions.values { deletion.cancel() }
        for work in clipWork.values { for task in work.values { task.cancel() } }
        for work in videoWork.values {
            for task in work.values { task.cancel() }
        }
    }

    func recoverTripMedia() async throws {
        let deletionIDs = try await database.pendingTripDeletions()
        for sessionID in deletionIDs {
            try Task.checkCancellation()
            do {
                try await deleteTrip(sessionID: sessionID)
            } catch {
                logger.error("Could not resume trip deletion: \(String(describing: error), privacy: .private)")
            }
        }
        try await database.recoverTripVideoOutputs(sessionsDirectory: sessionsDirectory())
        for id in try await database.pendingBookmarkClipIDs() {
            try Task.checkCancellation()
            let paths = try bookmarkClipPaths(id: id)
            try await database.reconcileBookmarkClip(id: id, staged: paths.staged, final: paths.final)
        }
    }

    func pinTripForClip(sessionID: String) async throws -> UUID {
        guard tripDeletions[sessionID] == nil, try await database.fetchSession(id: sessionID) != nil,
              tripDeletions[sessionID] == nil else { throw CancellationError() }
        let token = UUID()
        clipPins[sessionID, default: []].insert(token)
        return token
    }

    func unpinTripForClip(sessionID: String, token: UUID) async {
        clipPins[sessionID]?.remove(token)
        if clipPins[sessionID]?.isEmpty == true { clipPins[sessionID] = nil }
    }

    func exportBookmarkClip(
        id: String, sessionID: String,
        using render: @escaping @MainActor (URL) async throws -> EditedClip
    ) async throws -> EditedClip {
        if let existing = clipWork[sessionID]?[id] { return try await existing.value }
        guard tripDeletions[sessionID] == nil else { throw CancellationError() }
        let paths = try bookmarkClipPaths(id: id)
        let work = Task { [weak self] in
            guard let self else { throw CancellationError() }
            if let saved = try await database.fetchEditedClip(id: id) { return saved }
            guard try await remainingManagedBytes() > StorageWarningState.criticalThresholdBytes else {
                throw StorageError.insufficientClipSpace
            }
            try await database.reserveBookmarkClip(id: id, sessionID: sessionID)
            do {
                let metadata = try await render(paths.staged)
                try Task.checkCancellation()
                let output = AVURLAsset(url: paths.staged)
                guard try await output.load(.isPlayable), try await !output.loadTracks(withMediaType: .video).isEmpty
                else { throw StorageError.unplayableTripOutput }
                try Task.checkCancellation()
                var clip = metadata
                clip.filePath = paths.final.path
                try await database.publishBookmarkClip(clip, sessionID: sessionID, staged: paths.staged, final: paths.final)
                return clip
            } catch {
                try? await database.reconcileBookmarkClip(id: id, staged: paths.staged, final: paths.final)
                if let saved = try? await database.fetchEditedClip(id: id) { return saved }
                throw error
            }
        }
        clipWork[sessionID, default: [:]][id] = work
        defer {
            clipWork[sessionID]?[id] = nil
            if clipWork[sessionID]?.isEmpty == true { clipWork[sessionID] = nil }
        }
        return try await withTaskCancellationHandler {
            try await work.value
        } onCancel: {
            work.cancel()
        }
    }

    private func bookmarkClipPaths(id: String) throws -> (staged: URL, final: URL) {
        let folder = try Self.storageRootURL(fileManager: .default).appending(path: "clips", directoryHint: .isDirectory)
        return (folder.appending(path: "\(id).pending.mp4"), folder.appending(path: "\(id).mp4"))
    }

    /// The renderer writes only to its assigned staging file and cooperates with cancellation.
    func renderTripVideoOutput(
        sessionID: String, role: TripVideoRole,
        using render: @escaping @Sendable (URL) async throws -> [TripVideoOutput.RecordedSpan]
    ) async throws -> URL? {
        let sessions = try sessionsDirectory()
        guard tripDeletions[sessionID] == nil else { return nil }
        guard let attempt = try await database.reserveTripVideoOutput(
            sessionID: sessionID, role: role, sessionsDirectory: sessions
        ) else {
            let outputs = try await database.fetchTripVideoOutputs(sessionID: sessionID)
            guard let ready = outputs.first(where: { $0.role == role && $0.state == .ready }) else { return nil }
            let final = ready.finalURL(in: ready.directory(in: sessions))
            return FileManager.default.fileExists(atPath: final.path) ? final : nil
        }
        guard tripDeletions[sessionID] == nil else { throw CancellationError() }

        let directory = attempt.directory(in: sessions)
        let work = Task { [weak self] in
            try Task.checkCancellation()
            let spans = try await render(attempt.stagingURL(in: directory))
            try Task.checkCancellation()
            guard let self else { throw CancellationError() }
            try await database.prepareTripVideoOutput(attempt, spans: spans)
            try await publishTripVideoOutput(attempt)
        }

        videoWork[sessionID, default: [:]][attempt.attemptID] = work
        defer {
            videoWork[sessionID]?[attempt.attemptID] = nil
            if videoWork[sessionID]?.isEmpty == true { videoWork[sessionID] = nil }
        }

        do {
            try await withTaskCancellationHandler {
                try await work.value
            } onCancel: {
                work.cancel()
            }
            return attempt.finalURL(in: directory)
        } catch {
            try? await database.interruptTripVideoOutput(attempt, sessionsDirectory: sessions)
            throw error
        }
    }

    private func publishTripVideoOutput(_ attempt: TripVideoOutput) async throws {
        let sessions = try sessionsDirectory()
        let directory = attempt.directory(in: sessions)
        let staged = attempt.stagingURL(in: directory)
        let url = FileManager.default.fileExists(atPath: staged.path) ? staged : attempt.finalURL(in: directory)
        let asset = AVURLAsset(url: url)
        guard try await asset.load(.isPlayable),
              try await asset.load(.duration).seconds > 0,
              try await !asset.loadTracks(withMediaType: .video).isEmpty
        else { throw StorageError.unplayableTripOutput }
        try Task.checkCancellation()
        try await database.publishTripVideoOutput(attempt, sessionsDirectory: sessions)
    }

    private func sessionsDirectory() throws -> URL {
        try Self.storageRootURL(fileManager: .default).appending(path: "sessions", directoryHint: .isDirectory)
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
        let root = try Self.storageRootURL(fileManager: .default)
        try await database.writeTripThumbnail(data, sessionID: sessionId, to: Self.sessionThumbnailURL(root: root, sessionId: sessionId))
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

    /// A folder's size, with Trip Only captures (in `attachments` folders) and files still being
    /// written (`.pending.mp4`) counted apart as well.
    nonisolated static func sessionsUsage(
        at url: URL, fileManager: FileManager
    ) throws -> (total: Int64, captures: Int64, pending: Int64) {
        guard fileManager.fileExists(atPath: url.path) else { return (0, 0, 0) }
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey]
        guard let enumerator = fileManager.enumerator(
            at: url, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]
        ) else { return (0, 0, 0) }

        var total: Int64 = 0, captures: Int64 = 0, pending: Int64 = 0
        for case let fileURL as URL in enumerator {
            let values = try fileURL.resourceValues(forKeys: keys)
            guard values.isRegularFile == true else { continue }
            let size = Int64(values.fileSize ?? 0)
            total += size
            if fileURL.lastPathComponent.hasSuffix(".pending.mp4") {
                pending += size
            } else if fileURL.pathComponents.contains("attachments") {
                captures += size
            }
        }
        return (total, captures, pending)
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
