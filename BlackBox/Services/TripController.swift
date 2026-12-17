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

    private let database: DatabaseManagerProtocol
    private var state: State = .idle
    private var pendingWrite: Task<Void, Error>?

    init(database: DatabaseManagerProtocol) {
        self.database = database
    }

    isolated deinit {
        pendingWrite?.cancel()
    }

    func begin(at startTime: Date = .now) async throws -> Session? {
        guard case .idle = state else { return nil }
        let session = Session(startTime: startTime)
        state = .starting(session)
        do {
            try await persist(session)
            return session
        } catch {
            state = .idle
            throw error
        }
    }

    func activate(id: String) {
        guard case .starting(let session) = state, session.id == id else { return }
        state = .active(session)
    }

    func discardUnstartedTrip(id: String) async throws {
        guard case .starting(let session) = state, session.id == id else { return }
        state = .finishing
        defer { state = .idle }
        try await database.deleteSession(id: id)
    }

    func claimStop(id: String) -> Session? {
        guard case .active(let session) = state, session.id == id else { return nil }
        state = .stopping(session)
        return session
    }

    func setPaused(_ paused: Bool, id: String) async throws {
        guard case .active(var session) = state, session.id == id else { return }
        let status = paused ? "paused" : "active"
        session.status = status
        state = .active(session)
        try await persist(session)
    }

    func checkpointTopSpeed(_ speed: Double, id: String) async throws {
        guard case .active(var session) = state, session.id == id else { return }
        session.topSpeedKmh = speed
        state = .active(session)
        try await persist(session)
    }

    func finish(_ completed: Session) async throws {
        guard case .stopping(let session) = state, session.id == completed.id else { return }
        state = .finishing
        defer { state = .idle }
        try await persist(completed)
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
