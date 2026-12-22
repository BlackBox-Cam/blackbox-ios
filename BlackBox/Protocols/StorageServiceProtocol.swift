import Foundation

struct SessionDirectories: Sendable {
    let sessionRoot: URL
    let chunks: URL
}

protocol StorageServiceProtocol: Sendable {
    /// Ensures the base directory layout exists and returns the created/located session directories.
    func createSessionDirectories(sessionId: String) async throws -> SessionDirectories

    /// Total bytes used by all BlackBox storage (sessions + clips + thumbnails).
    func totalUsedBytes() async throws -> Int64

    /// Approximate available bytes on the underlying volume.
    func availableBytes() async throws -> Int64

    func recordingStorageCapacity() async throws -> RecordingStorageCapacity

    /// Space remaining under both the storage cap and the device reserve.
    func remainingManagedBytes() async throws -> Int64

    /// Warning state for the current storage situation.
    func storageWarningState() async throws -> StorageWarningState

    /// Estimates remaining recording time given an expected average byte rate.
    func estimateRemainingRecordingSeconds(averageBytesPerSecond: Int64) async throws -> Int

    /// Deletes oldest sessions until total used bytes are <= cap.
    func enforceStorageCap(capBytes: Int64) async throws
    func enforceStorageCapIfNeeded(excludingSessionIDs: Set<String>) async
    /// Deletes recordings by the "When full, delete" rule, even when automatic cleanup is off,
    /// until about 500 MB is free again. Returns the storage state afterwards.
    /// Space used in all, by drives and by clips.
    func storageBreakdown() async throws -> StorageBreakdown
    func freeUpSpaceNow(excludingSessionIDs: Set<String>) async throws -> StorageWarningState

    func renderTripVideoOutput(
        sessionID: String, role: TripVideoRole,
        using render: @escaping @Sendable (URL) async throws -> [TripVideoOutput.RecordedSpan]
    ) async throws -> URL?
    func pinTripForClip(sessionID: String) async throws -> UUID
    func unpinTripForClip(sessionID: String, token: UUID) async
    func exportBookmarkClip(
        id: String, sessionID: String,
        using render: @escaping @MainActor (URL) async throws -> EditedClip
    ) async throws -> EditedClip
    func deleteTrip(sessionID: String) async throws
    func deleteSessionData(sessionId: String) async throws
    func deleteClipData(clipId: String, filePath: String) async throws
    func fetchThumbnailData(clipId: String) async throws -> Data?
    func saveThumbnailData(_ data: Data, clipId: String) async throws
    func fetchSessionThumbnailData(sessionId: String) async throws -> Data?
    func saveSessionThumbnailData(_ data: Data, sessionId: String) async throws
}
