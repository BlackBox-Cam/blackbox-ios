import Foundation
import Observation

@MainActor
@Observable
final class SessionHistoryViewModel {
    private(set) var sessions: Loadable<[Session]> = .idle
    private(set) var isDeleting = false

    private let database: DatabaseManagerProtocol
    private let storageService: StorageServiceProtocol
    private let sessionLibraryRefreshController: SessionLibraryRefreshController
    private let thermalMonitor: ThermalMonitorProtocol

    @ObservationIgnored private var loadTask: Task<Void, Never>?

    init(
        database: DatabaseManagerProtocol,
        storageService: StorageServiceProtocol,
        sessionLibraryRefreshController: SessionLibraryRefreshController,
        thermalMonitor: ThermalMonitorProtocol
    ) {
        self.database = database
        self.storageService = storageService
        self.sessionLibraryRefreshController = sessionLibraryRefreshController
        self.thermalMonitor = thermalMonitor
    }

    var activeThermalWarningState: ThermalWarningState? {
        guard thermalMonitor.shouldShowAppWideWarning else { return nil }
        return thermalMonitor.activeWarningState
    }

    func dismissThermalWarning() {
        thermalMonitor.dismissCurrentWarning()
    }

    func onAppear() {
        guard case .idle = sessions else { return }
        loadSessions(showLoadingState: true)
    }

    func refresh() {
        loadSessions(showLoadingState: false)
    }

    func deleteSession(id: String) async {
        guard !isDeleting else { return }

        isDeleting = true
        defer { isDeleting = false }

        do {
            try await storageService.deleteSessionData(sessionId: id)
            try await database.deleteSession(id: id)
            sessionLibraryRefreshController.invalidate()
            removeSessionFromState(id: id)
        } catch {
            sessions = .failed(error.localizedDescription)
        }
    }

    func deleteSessions(ids: Set<String>) async {
        for id in ids {
            await deleteSession(id: id)
        }
    }

    private func loadSessions(showLoadingState: Bool) {
        loadTask?.cancel()
        if showLoadingState || !isShowingLoadedSessions {
            sessions = .loading
        }

        loadTask = Task { [weak self] in
            guard let self else { return }

            do {
                let loadedSessions = try await database.fetchAllSessions()
                try Task.checkCancellation()
                sessions = .loaded(loadedSessions)
            } catch is CancellationError {
                return
            } catch {
                sessions = .failed(error.localizedDescription)
            }
        }
    }

    private var isShowingLoadedSessions: Bool {
        if case .loaded = sessions {
            return true
        }

        return false
    }

    private func removeSessionFromState(id: String) {
        guard case .loaded(let loadedSessions) = sessions else { return }
        sessions = .loaded(loadedSessions.filter { $0.id != id })
    }

    deinit {
        loadTask?.cancel()
    }
}
