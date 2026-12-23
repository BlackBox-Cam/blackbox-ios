import Foundation

/// Owns the current trip and serializes durable session snapshots across asynchronous transitions.
@MainActor
final class TripController {
    private enum State {
        case idle
        case starting(Session)
        case active(Session)
        case stopping(Session)
        case finishing
    }

    enum StartError: LocalizedError {
        case deviceStorageUnavailable

        var errorDescription: String? { RecordingStorageCapacity.unavailableMessage }
    }

    private let storageService: StorageServiceProtocol?
    private let database: DatabaseManagerProtocol
    private var state: State = .idle
    private var pendingWrite: Task<Void, Error>?

    init(database: DatabaseManagerProtocol, storageService: StorageServiceProtocol? = nil) {
        self.database = database
        self.storageService = storageService
    }

    isolated deinit {
        pendingWrite?.cancel()
    }

    var hasActiveTrip: Bool {
        if case .idle = state { return false }
        return true
    }

    func begin(
        mode: TripRecordingMode = .video,
        reason: TripStartReason = .manual,
        at startTime: Date = .now,
        planID: String? = nil,
        usesDualCamera: Bool = false
    ) async throws -> Session? {
        guard case .idle = state else { return nil }
        let session = Session(
            startTime: startTime,
            recordingMode: mode,
            startReason: reason,
            activeDurationSeconds: 0,
            distanceCoverage: .unavailable,
            usesDualCamera: usesDualCamera && mode == .video ? true : nil
        )
        state = .starting(session)
        do {
            if let storageService,
               let capacity = try? await storageService.recordingStorageCapacity(),
               !capacity.hasRecordingSpace {
                throw StartError.deviceStorageUnavailable
            }
            try Task.checkCancellation()
            if let planID {
                guard try await database.claimPlan(id: planID, session: session) else {
                    state = .idle
                    return nil
                }
            } else {
                try await persist(session)
            }
            return session
        } catch {
            state = .idle
            throw error
        }
    }

    func restorePausedTrip(_ session: Session) {
        guard case .idle = state, session.status == "paused", session.endTime == nil else { return }
        state = .active(session)
    }

    func activate(id: String) {
        guard case .starting(let session) = state, session.id == id else { return }
        state = .active(session)
    }

    func recordVideoLocationPreference(_ enabled: Bool, id: String) async throws {
        guard case .active(var session) = state, session.id == id else { return }
        session.videoLocationEnabled = enabled
        state = .active(session)
        try await persist(session)
    }

    func discardUnstartedTrip(id: String) async throws {
        guard case .starting(let session) = state, session.id == id else { return }
        state = .finishing
        defer { state = .idle }
        try await database.discardUnstartedSession(id: id)
    }

    func claimStop(id: String) -> Session? {
        guard case .active(let session) = state, session.id == id else { return nil }
        state = .stopping(session)
        return session
    }

    func setPaused(
        _ paused: Bool,
        id: String,
        activeDuration: TimeInterval,
        recordedAt: Date
    ) async throws {
        guard case .active(var session) = state, session.id == id else { return }
        let status = paused ? "paused" : "active"
        session.status = status
        session.activeDurationSeconds = activeDuration
        session.lastRecordedAt = recordedAt
        state = .active(session)
        try await persist(session)
    }

    func checkpointProgress(
        id: String,
        topSpeed: Double,
        activeDuration: TimeInterval,
        recordedAt: Date
    ) async throws {
        guard case .active(var session) = state, session.id == id,
              session.status == "active" else { return }
        session.topSpeedKmh = max(session.topSpeedKmh, topSpeed)
        session.activeDurationSeconds = activeDuration
        session.lastRecordedAt = recordedAt
        state = .active(session)
        try await persist(session)
    }

    func finish(_ completed: Session) async throws {
        guard case .stopping(let session) = state, session.id == completed.id else { return }
        state = .finishing
        do {
            try await persist(completed)
            state = .idle
        } catch {
            state = .stopping(session)
            throw error
        }
    }

    private func persist(_ session: Session) async throws {
        let previous = pendingWrite
        let write = Task { [database] in
            // A newer snapshot supersedes a failed write, but must follow it on disk.
            _ = await previous?.result
            try Task.checkCancellation()
            try await database.saveSession(session)
        }
        pendingWrite = write
        try await write.value
    }
}
