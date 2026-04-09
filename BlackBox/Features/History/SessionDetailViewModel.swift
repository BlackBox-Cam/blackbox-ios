import Foundation
import Observation

@MainActor
@Observable
final class SessionDetailViewModel {
    private(set) var session: Loadable<Session> = .idle
    private(set) var locationPointCount: Int = 0
    private(set) var chunkCount: Int = 0
    private(set) var isDeleting = false

    private let sessionId: String
    private let database: DatabaseManagerProtocol
    private let storageService: StorageServiceProtocol
    private let sessionLibraryRefreshController: SessionLibraryRefreshController
    private let appSettings: AppSettings
    private let thermalMonitor: ThermalMonitorProtocol

    @ObservationIgnored private var loadTask: Task<Void, Never>?

    init(
        sessionId: String,
        database: DatabaseManagerProtocol,
        storageService: StorageServiceProtocol,
        sessionLibraryRefreshController: SessionLibraryRefreshController,
        appSettings: AppSettings,
        thermalMonitor: ThermalMonitorProtocol
    ) {
        self.sessionId = sessionId
        self.database = database
        self.storageService = storageService
        self.sessionLibraryRefreshController = sessionLibraryRefreshController
        self.appSettings = appSettings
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
        guard case .idle = session else { return }

        session = .loading
        loadTask = Task { [weak self] in
            guard let self else { return }

            do {
                guard let loadedSession = try await database.fetchSession(id: sessionId) else {
                    session = .failed("Session not found")
                    return
                }

                async let locationPoints = database.fetchLocationPoints(sessionId: sessionId)
                async let videoChunks = database.fetchVideoChunks(sessionId: sessionId)

                let resolvedLocationPoints = try await locationPoints
                let resolvedVideoChunks = try await videoChunks
                try Task.checkCancellation()

                locationPointCount = resolvedLocationPoints.count
                chunkCount = resolvedVideoChunks.count
                session = .loaded(loadedSession)
            } catch is CancellationError {
                return
            } catch {
                session = .failed(error.localizedDescription)
            }
        }
    }

    var formattedDuration: String {
        guard case .loaded(let loadedSession) = session else { return "--:--:--" }

        let duration = max(0, (loadedSession.endTime ?? .now).timeIntervalSince(loadedSession.startTime))
        return Duration.seconds(duration).formatted(.time(pattern: .hourMinuteSecond(padHourToLength: 2)))
    }

    var formattedDistance: String {
        guard case .loaded(let loadedSession) = session else { return "0 m" }

        if loadedSession.totalDistanceMetres >= 1_000 {
            return "\((loadedSession.totalDistanceMetres / 1_000).formatted(.number.precision(.fractionLength(1)))) km"
        }

        return "\(loadedSession.totalDistanceMetres.formatted(.number.precision(.fractionLength(0)))) m"
    }

    var formattedAverageSpeed: String {
        guard case .loaded(let loadedSession) = session else { return appSettings.formatSpeed(0, includeAverageSuffix: true) }
        return appSettings.formatSpeed(loadedSession.averageSpeedKmh, includeAverageSuffix: true)
    }

    var formattedTopSpeed: String {
        guard case .loaded(let loadedSession) = session else { return appSettings.formatSpeed(0) }
        return appSettings.formatSpeed(loadedSession.topSpeedKmh)
    }

    var formattedLocationPointCount: String {
        locationPointCount.formatted(.number)
    }

    var formattedFileSize: String {
        guard case .loaded(let loadedSession) = session else { return "0 bytes" }
        return loadedSession.totalFileSizeBytes.formatted(.byteCount(style: .file))
    }

    var shareConfirmationItem: ShareConfirmationItem? {
        guard case .loaded(let loadedSession) = session else { return nil }

        return ShareConfirmationItem(
            source: .session(loadedSession.id),
            fileName: "Session-\(loadedSession.startTime.formatted(date: .numeric, time: .omitted)).mp4",
            durationSeconds: max(0, (loadedSession.endTime ?? .now).timeIntervalSince(loadedSession.startTime)),
            fileSizeBytes: loadedSession.totalFileSizeBytes
        )
    }

    func deleteSession() async -> Bool {
        guard !isDeleting else { return false }

        isDeleting = true
        defer { isDeleting = false }

        do {
            try await storageService.deleteSessionData(sessionId: sessionId)
            try await database.deleteSession(id: sessionId)
            sessionLibraryRefreshController.invalidate()
            return true
        } catch {
            session = .failed(error.localizedDescription)
            return false
        }
    }

    deinit {
        loadTask?.cancel()
    }
}
