import Foundation
import Observation
import UIKit

@MainActor
@Observable
final class SessionHistoryViewModel: ThermalWarningPresenting {
    private(set) var sessions: Loadable<[Session]> = .idle
    private(set) var isDeleting = false
    /// Per-drive extras loaded as rows appear: the route for trip thumbnails and the plan, if any.
    private(set) var details: [String: Details] = [:]

    struct Details {
        let route: RecordedRoute?
        let plan: PlannedTrip?
    }

    private let database: DatabaseManagerProtocol
    private let storageService: StorageServiceProtocol
    private let sessionLibraryRefreshController: SessionLibraryRefreshController
    private let thermalMonitor: ThermalMonitorProtocol
    private let thumbnailStore: ThumbnailStore

    @ObservationIgnored private var loadTask: Task<Void, Never>?

    init(
        database: DatabaseManagerProtocol,
        storageService: StorageServiceProtocol,
        sessionLibraryRefreshController: SessionLibraryRefreshController,
        thermalMonitor: ThermalMonitorProtocol,
        thumbnailStore: ThumbnailStore
    ) {
        self.thumbnailStore = thumbnailStore
        self.database = database
        self.storageService = storageService
        self.sessionLibraryRefreshController = sessionLibraryRefreshController
        self.thermalMonitor = thermalMonitor
    }

    var thermalWarningMonitor: ThermalMonitorProtocol {
        thermalMonitor
    }

    /// Loaded drives grouped under day labels, newest day first as fetched.
    var sessionDays: [SessionDayGroup] {
        guard case .loaded(let sessions) = sessions else { return [] }
        return SessionDayGroup.grouping(sessions)
    }

    /// "16 trips · 6.3 GB" under the History title.
    var librarySummary: String? {
        guard case .loaded(let sessions) = sessions, !sessions.isEmpty else { return nil }
        let count = sessions.count
        let totalBytes = sessions.reduce(Int64(0)) { $0 + $1.totalFileSizeBytes }
        return "\(count.formatted(.number)) \(count == 1 ? "trip" : "trips") · \(DisplayFormatting.fileSize(totalBytes))"
    }

    /// Bumps whenever a drive is saved or deleted anywhere in the app.
    var libraryRevision: Int {
        sessionLibraryRefreshController.revision
    }

    /// First load shows the spinner; later loads keep the current list on screen.
    func thumbnail(for sessionId: String) -> UIImage? {
        thumbnailStore.thumbnail(forSession: sessionId)
    }

    func loadThumbnail(for sessionId: String) async {
        await thumbnailStore.loadThumbnail(forSession: sessionId)
    }

    /// Loads a row's plan, and for a trip-only drive its route, once. A failed load leaves the row plain.
    func loadDetails(for session: Session) async {
        guard details[session.id] == nil else { return }
        async let fetchedPlan = database.fetchPlan(sessionID: session.id)
        var route: RecordedRoute?
        if session.recordingMode == .noMedia {
            route = try? await RecordedRouteLoader(database: database).load(session)
        }
        let plan = try? await fetchedPlan
        guard !Task.isCancelled else { return }
        details[session.id] = Details(route: route, plan: plan)
    }

    func loadOrRefresh() {
        if case .idle = sessions {
            loadSessions(showLoadingState: true)
        } else {
            refresh()
        }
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
            thumbnailStore.forget(sessionId: id)
            details[id] = nil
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
