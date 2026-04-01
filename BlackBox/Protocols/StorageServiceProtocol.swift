import Foundation

protocol StorageServiceProtocol: Sendable {
    func totalUsedBytes() async throws -> Int64
    func availableBytes() async throws -> Int64

    func enforceStorageCap(capBytes: Int64) async throws

    func deleteSessionData(sessionId: String) async throws
    func deleteClipData(clipId: String) async throws
}
