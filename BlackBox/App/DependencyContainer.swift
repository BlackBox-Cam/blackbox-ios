import Foundation
import Observation

@MainActor
@Observable
final class ClipsLibraryRefreshController {
    private(set) var revision: Int = 0

    func invalidate() {
        revision += 1
    }
}

@MainActor
@Observable
final class SessionLibraryRefreshController {
    private(set) var revision: Int = 0

    func invalidate() {
        revision += 1
    }
}

@MainActor
final class DependencyContainer {
    let appSettings: AppSettings
    let database: DatabaseManagerProtocol
    let tripController: TripController
    let cameraService: CameraService
    let locationService: LocationServiceProtocol
    let speedService: SpeedServiceProtocol
    let thermalMonitor: ThermalMonitor
    let audioSessionService: AudioSessionService
    let storageService: StorageServiceProtocol
    let videoEditorService: VideoEditorService
    let shareService: ShareService
    let activeVideoCodec: VideoCodec
    let clipsLibraryRefreshController: ClipsLibraryRefreshController
    let sessionLibraryRefreshController: SessionLibraryRefreshController
    let thumbnailStore: ThumbnailStore

    init(
        appSettings: AppSettings,
        database: DatabaseManagerProtocol,
        cameraService: CameraService,
        locationService: LocationServiceProtocol,
        speedService: SpeedServiceProtocol,
        thermalMonitor: ThermalMonitor,
        audioSessionService: AudioSessionService,
        storageService: StorageServiceProtocol,
        videoEditorService: VideoEditorService,
        shareService: ShareService,
        activeVideoCodec: VideoCodec,
        clipsLibraryRefreshController: ClipsLibraryRefreshController = ClipsLibraryRefreshController(),
        sessionLibraryRefreshController: SessionLibraryRefreshController = SessionLibraryRefreshController()
    ) {
        self.appSettings = appSettings
        self.database = database
        self.tripController = TripController(database: database)
        self.cameraService = cameraService
        self.locationService = locationService
        self.speedService = speedService
        self.thermalMonitor = thermalMonitor
        self.audioSessionService = audioSessionService
        self.storageService = storageService
        self.videoEditorService = videoEditorService
        self.shareService = shareService
        self.activeVideoCodec = activeVideoCodec
        self.clipsLibraryRefreshController = clipsLibraryRefreshController
        self.sessionLibraryRefreshController = sessionLibraryRefreshController
        self.thumbnailStore = ThumbnailStore(database: database, storageService: storageService)
    }

    convenience init() throws {
        self.init(database: try DatabaseManager())
    }

    /// Builds everything else around a database that's already open, so launch can open it
    /// as its own step.
    convenience init(database: DatabaseManager) {
        let appSettings = AppSettings()
        let activeCodec = VideoCodecDetector.preferredCodecForRecording()
        UserDefaults.standard.set(activeCodec.rawValue, forKey: "blackbox.activeVideoCodec")
        let cameraService = CameraService(
            defaultPosition: appSettings.defaultCameraPosition,
            recordingPreset: appSettings.recordingPreset
        )
        let speedService = SpeedService(usesMph: appSettings.usesMph)
        self.init(
            appSettings: appSettings,
            database: database,
            cameraService: cameraService,
            locationService: LocationService(),
            speedService: speedService,
            thermalMonitor: ThermalMonitor(),
            audioSessionService: AudioSessionService(),
            storageService: StorageService(database: database),
            videoEditorService: VideoEditorService(),
            shareService: ShareService(),
            activeVideoCodec: activeCodec,
            clipsLibraryRefreshController: ClipsLibraryRefreshController(),
            sessionLibraryRefreshController: SessionLibraryRefreshController()
        )
        applySettings()
    }

    func applySettings() {
        cameraService.applySettings(
            defaultPosition: appSettings.defaultCameraPosition,
            recordingPreset: appSettings.recordingPreset
        )
        speedService.setUsesMph(appSettings.usesMph)
    }

    func makeHomeViewModel() -> HomeViewModel {
        HomeViewModel(
            database: database,
            storageService: storageService,
            thermalMonitor: thermalMonitor,
            locationService: locationService
        )
    }

    func makeActiveSessionViewModel() -> ActiveSessionViewModel {
        applySettings()
        return ActiveSessionViewModel(
            cameraService: cameraService,
            locationService: locationService,
            speedService: speedService,
            thermalMonitor: thermalMonitor,
            audioSessionService: audioSessionService,
            storageService: storageService,
            database: database,
            tripController: tripController,
            activeVideoCodec: activeVideoCodec,
            recordsAudio: appSettings.recordAudio,
            appSettings: appSettings
        )
    }

    func makeSessionSummaryViewModel(sessionId: String) -> SessionSummaryViewModel {
        SessionSummaryViewModel(
            sessionId: sessionId,
            database: database,
            storageService: storageService,
            appSettings: appSettings
        )
    }

    func makeVideoPlayerViewModel(sessionId: String) -> VideoPlayerViewModel {
        VideoPlayerViewModel(
            sessionId: sessionId,
            database: database,
            appSettings: appSettings
        )
    }

    func makeVideoPlayerViewModel(clipId: String) -> VideoPlayerViewModel {
        VideoPlayerViewModel(
            clipId: clipId,
            database: database,
            appSettings: appSettings,
            storageService: storageService,
            clipsLibraryRefreshController: clipsLibraryRefreshController
        )
    }

    func makeTrimViewModel(sessionId: String) -> TrimViewModel {
        TrimViewModel(
            sessionId: sessionId,
            database: database,
            videoEditorService: videoEditorService,
            clipsLibraryRefreshController: clipsLibraryRefreshController
        )
    }

    func makeTrimViewModel(clipId: String) -> TrimViewModel {
        TrimViewModel(
            clipId: clipId,
            database: database,
            videoEditorService: videoEditorService,
            clipsLibraryRefreshController: clipsLibraryRefreshController
        )
    }

    func makeMergeFlowViewModel(preselectedSessionId: String?) -> MergeFlowViewModel {
        MergeFlowViewModel(
            preselectedSessionId: preselectedSessionId,
            database: database,
            videoEditorService: videoEditorService,
            thumbnailStore: thumbnailStore,
            clipsLibraryRefreshController: clipsLibraryRefreshController
        )
    }

    func makeSavedClipsViewModel() -> SavedClipsViewModel {
        SavedClipsViewModel(
            database: database,
            storageService: storageService,
            clipsLibraryRefreshController: clipsLibraryRefreshController
        )
    }

    func makeSessionHistoryViewModel() -> SessionHistoryViewModel {
        SessionHistoryViewModel(
            database: database,
            storageService: storageService,
            sessionLibraryRefreshController: sessionLibraryRefreshController,
            thermalMonitor: thermalMonitor,
            thumbnailStore: thumbnailStore
        )
    }

    func makeSessionDetailViewModel(sessionId: String) -> SessionDetailViewModel {
        SessionDetailViewModel(
            sessionId: sessionId,
            database: database,
            storageService: storageService,
            sessionLibraryRefreshController: sessionLibraryRefreshController,
            appSettings: appSettings,
            thermalMonitor: thermalMonitor
        )
    }

    func makeSettingsViewModel() -> SettingsViewModel {
        SettingsViewModel(
            thermalMonitor: thermalMonitor,
            storageService: storageService,
            database: database,
            sessionLibraryRefreshController: sessionLibraryRefreshController,
            clipsLibraryRefreshController: clipsLibraryRefreshController
        )
    }
}
