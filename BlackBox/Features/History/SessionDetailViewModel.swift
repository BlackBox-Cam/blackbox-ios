import Foundation
import UIKit
import Observation

@MainActor
@Observable
final class SessionDetailViewModel: ThermalWarningPresenting {
    private(set) var session: Loadable<Session> = .idle
    private(set) var locationPointCount: Int = 0
    /// Speed over time; `nil` when the drive has too few location points to draw.
    private(set) var speedChartData: SpeedChartData?
    private(set) var hasPlayableVideo = false
    private(set) var isDeleting = false

    let recordedRoute: RecordedRouteViewModel

    private let sessionId: String
    let bookmarkReview: TripBookmarkReviewModel

    var attachmentStore: TripAttachmentStore { TripAttachmentStore(database: database) }

    private let database: DatabaseManagerProtocol
    private let storageService: StorageServiceProtocol
    private let sessionLibraryRefreshController: SessionLibraryRefreshController
    private let appSettings: AppSettings
    private let thermalMonitor: ThermalMonitorProtocol
    private let thumbnailStore: ThumbnailStore?

    @ObservationIgnored private var loadTask: Task<Void, Never>?

    init(
        sessionId: String,
        database: DatabaseManagerProtocol,
        storageService: StorageServiceProtocol,
        sessionLibraryRefreshController: SessionLibraryRefreshController,
        appSettings: AppSettings,
        thermalMonitor: ThermalMonitorProtocol,
        thumbnailStore: ThumbnailStore? = nil
    ) {
        self.sessionId = sessionId
        self.thumbnailStore = thumbnailStore
        self.database = database
        bookmarkReview = TripBookmarkReviewModel(database: database)
        self.storageService = storageService
        self.sessionLibraryRefreshController = sessionLibraryRefreshController
        self.appSettings = appSettings
        self.recordedRoute = RecordedRouteViewModel(database: database, appSettings: appSettings)
        self.thermalMonitor = thermalMonitor
    }

    /// The drive's first frame, for the video at the top.
    var thumbnail: UIImage? {
        thumbnailStore?.thumbnail(forSession: sessionId)
    }

    func loadThumbnail() async {
        await thumbnailStore?.loadThumbnail(forSession: sessionId)
    }

    var thermalWarningMonitor: ThermalMonitorProtocol {
        thermalMonitor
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
                if loadedSession.recordingMode == .video {
                    let chunks = (try? await database.fetchVideoChunks(sessionId: sessionId)) ?? []
                    hasPlayableVideo = await MediaPathResolver.hasPlayableVideo(in: chunks)
                }
                let resolvedLocationPoints = try await locationPoints
                try Task.checkCancellation()

                locationPointCount = resolvedLocationPoints.count
                speedChartData = SpeedChartData.make(
                    from: resolvedLocationPoints,
                    averageSpeedKmh: loadedSession.averageSpeedKmh,
                    usesMph: appSettings.usesMph,
                    unitLabel: appSettings.speedUnitLabel
                )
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

        return DisplayFormatting.sessionDuration(
            seconds: loadedSession.duration(),
            style: .paddedHours
        )
    }

    var formattedDistance: String {
        guard case .loaded(let loadedSession) = session else { return "0 m" }

        return DisplayFormatting.distance(for: loadedSession)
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
        guard hasPlayableVideo, case .loaded(let loadedSession) = session, loadedSession.usesDualCamera != true else { return nil }

        return ShareConfirmationItem(
            source: .session(loadedSession.id),
            fileName: "Session-\(loadedSession.startTime.formatted(date: .numeric, time: .omitted)).mp4",
            durationSeconds: loadedSession.duration(),
            fileSizeBytes: loadedSession.totalFileSizeBytes,
            videoLocationEnabled: loadedSession.videoLocationEnabled
        )
    }

    func deleteSession() async -> Bool {
        guard !isDeleting else { return false }

        isDeleting = true
        defer { isDeleting = false }

        do {
            try await storageService.deleteTrip(sessionID: sessionId)
            recordedRoute.invalidate()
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
