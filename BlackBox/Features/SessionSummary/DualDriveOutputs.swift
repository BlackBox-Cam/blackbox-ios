import Foundation
import Observation

/// The three saved videos of a both-cameras drive: Rear only and Front only (ready as soon as
/// the drive is saved) and Combined, which is made afterwards and can fail and be retried.
@MainActor
@Observable
final class DualDriveOutputs {
    struct Original: Equatable {
        let duration: TimeInterval
        let bytes: Int64
    }

    enum Combined: Equatable {
        case making
        case ready(duration: TimeInterval, bytes: Int64)
        /// `spaceNeeded` is set when the phone is short of the space the render needs.
        case failed(spaceNeeded: Int64?)
    }

    private(set) var rear: Original?
    private(set) var front: Original?
    private(set) var combined: Combined = .making
    private(set) var isRetrying = false
    private(set) var retryError: String?

    private let database: DatabaseManagerProtocol
    private let storageService: StorageServiceProtocol

    init(database: DatabaseManagerProtocol, storageService: StorageServiceProtocol) {
        self.database = database
        self.storageService = storageService
    }

    var isMakingCombined: Bool { combined == .making || isRetrying }

    /// Loads the videos, then keeps checking while Combined is being made.
    func watch(sessionID: String) async {
        while !Task.isCancelled {
            await load(sessionID: sessionID)
            guard isMakingCombined else { return }
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
        }
    }

    func load(sessionID: String) async {
        guard let chunks = try? await database.fetchVideoChunks(sessionId: sessionID, role: nil),
              let outputs = try? await database.fetchTripVideoOutputs(sessionID: sessionID),
              !Task.isCancelled else { return }
        rear = Self.original(chunks.filter { $0.role == .rear })
        front = Self.original(chunks.filter { $0.role == .front })

        guard !isRetrying else { return }
        let saved = outputs.first { $0.role == .combined }
        switch saved?.state {
        // No row yet: the render is queued right after Stop and reserves its row first.
        case .pending, nil:
            combined = .making
        case .ready:
            if let saved, let url = MediaPathResolver.resolveTripVideoOutputURL(for: saved) {
                let bytes = Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
                let duration = saved.recordedSpans?.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) }
                    ?? max(rear?.duration ?? 0, front?.duration ?? 0)
                combined = .ready(duration: duration, bytes: bytes)
            } else {
                combined = .failed(spaceNeeded: nil)
            }
        case .interrupted:
            combined = .failed(spaceNeeded: await spaceNeeded(for: chunks))
        }
    }

    /// Makes the Combined video again. Recovery and retry converge on one Combined file.
    func retry(sessionID: String) async {
        guard !isRetrying else { return }
        isRetrying = true
        retryError = nil
        combined = .making
        do {
            try await CombinedVideoRenderer.render(sessionID: sessionID, database: database, storage: storageService)
        } catch is CancellationError {
            isRetrying = false
            return
        } catch {
            retryError = error.localizedDescription
        }
        isRetrying = false
        await load(sessionID: sessionID)
    }

    /// The render needs at least as much free space as both originals together.
    private func spaceNeeded(for chunks: [VideoChunk]) async -> Int64? {
        guard let available = try? await storageService.availableBytes() else { return nil }
        let needed = chunks.reduce(into: Int64(0)) { $0 += $1.fileSizeBytes } - available
        return needed > 0 ? needed : nil
    }

    private static func original(_ chunks: [VideoChunk]) -> Original? {
        guard !chunks.isEmpty else { return nil }
        return Original(
            duration: chunks.reduce(0) { $0 + ($1.playableDuration ?? $1.endTime.timeIntervalSince($1.startTime)) },
            bytes: chunks.reduce(into: Int64(0)) { $0 += $1.fileSizeBytes }
        )
    }
}
