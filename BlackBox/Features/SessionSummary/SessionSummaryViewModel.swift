import Foundation
import Observation

@MainActor
@Observable
final class SessionSummaryViewModel {
    private(set) var session: Loadable<Session> = .idle
    private(set) var locationPointCount: Int = 0
    /// Speed over time; `nil` when the drive has too few location points to draw.
    private(set) var speedChartData: SpeedChartData?
    private(set) var hasPlayableVideo = false
    private(set) var isDeleting = false

    let recordedRoute: RecordedRouteViewModel
    /// Rear only, Front only and Combined, on a both-cameras drive.
    let dualOutputs: DualDriveOutputs

    private let sessionId: String
    let bookmarkReview: TripBookmarkReviewModel

    var attachmentStore: TripAttachmentStore { TripAttachmentStore(database: database) }

    private let database: DatabaseManagerProtocol
    private let storageService: StorageServiceProtocol
    private let appSettings: AppSettings

    @ObservationIgnored private var loadTask: Task<Void, Never>?

    init(
        sessionId: String,
        database: DatabaseManagerProtocol,
        storageService: StorageServiceProtocol,
        appSettings: AppSettings
    ) {
        self.sessionId = sessionId
        self.database = database
        bookmarkReview = TripBookmarkReviewModel(database: database)
        self.storageService = storageService
        self.appSettings = appSettings
        self.recordedRoute = RecordedRouteViewModel(database: database, appSettings: appSettings)
        self.dualOutputs = DualDriveOutputs(database: database, storageService: storageService)
        captures = TripAttachmentReviewModel(sessionID: sessionId, store: TripAttachmentStore(database: database))
    }

    /// A Trip Only drive's photos and videos, shared by the route map's pins and the Captures card.
    let captures: TripAttachmentReviewModel

    /// Saves this drive's plan as a saved route.
    func saveRoute(named input: String) async -> Bool {
        let name = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let plan = recordedRoute.plan else { return false }
        let template = TripTemplate(id: UUID().uuidString, name: name, plan: PlannedTrip(
            start: plan.start, end: plan.end, requestedMode: plan.requestedMode, route: plan.route,
            automatic: plan.automatic, stops: plan.stops, usesDualCamera: plan.usesDualCamera
        ))
        do {
            return try await database.saveTripTemplate(template, replacing: false)
        } catch {
            return false
        }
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
                if loadedSession.recordingMode == .video {
                    let chunks = (try? await database.fetchVideoChunks(sessionId: sessionId)) ?? []
                    hasPlayableVideo = await MediaPathResolver.hasPlayableVideo(in: chunks)
                }
                try Task.checkCancellation()

                locationPointCount = locationPoints.count
                speedChartData = SpeedChartData.make(
                    from: locationPoints,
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

        let totalSeconds = Int(loadedSession.duration())
        let hours = totalSeconds / 3_600
        let minutes = (totalSeconds % 3_600) / 60
        let seconds = totalSeconds % 60

        return "\(twoDigits(hours)):\(twoDigits(minutes)):\(twoDigits(seconds))"
    }

    var formattedDistance: String {
        guard case .loaded(let loadedSession) = session else { return "0 m" }

        return DisplayFormatting.distance(for: loadedSession)
    }

    var formattedAverageSpeed: String {
        formattedSpeed(\.averageSpeedKmh)
    }

    var formattedTopSpeed: String {
        formattedSpeed(\.topSpeedKmh)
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
            return true
        } catch {
            session = .failed(error.localizedDescription)
            return false
        }
    }

    private func formattedSpeed(_ keyPath: KeyPath<Session, Double>) -> String {
        guard case .loaded(let loadedSession) = session else {
            return appSettings.formatSpeed(0)
        }

        return appSettings.formatSpeed(loadedSession[keyPath: keyPath])
    }

    private func twoDigits(_ value: Int) -> String {
        value.formatted(.number.precision(.integerLength(2)))
    }

    deinit {
        loadTask?.cancel()
    }
}
