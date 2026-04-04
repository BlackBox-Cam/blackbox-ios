import Foundation
import Observation

@MainActor
@Observable
final class SessionSummaryViewModel {
    private(set) var session: Loadable<Session> = .idle
    private(set) var locationPointCount: Int = 0

    private let sessionId: String
    private let database: DatabaseManagerProtocol

    @ObservationIgnored private var loadTask: Task<Void, Never>?

    init(sessionId: String, database: DatabaseManagerProtocol) {
        self.sessionId = sessionId
        self.database = database
    }

    func onAppear() {
        guard case .idle = session else { return }

        session = .loading
        loadTask = Task { [weak self] in
            guard let self else { return }

            do {
                guard let loadedSession = try await database.fetchSession(id: sessionId) else {
                    session = .failed("Session not found")
                    return
                }

                let locationPoints = try await database.fetchLocationPoints(sessionId: sessionId)
                try Task.checkCancellation()

                locationPointCount = locationPoints.count
                session = .loaded(loadedSession)
            } catch is CancellationError {
                return
            } catch {
                session = .failed(error.localizedDescription)
            }
        }
    }

    deinit {
        loadTask?.cancel()
    }
}
