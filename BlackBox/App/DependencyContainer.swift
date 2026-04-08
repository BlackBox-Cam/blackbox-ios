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
final class DependencyContainer {
    let database: DatabaseManagerProtocol
    let cameraService: CameraService
    let locationService: LocationServiceProtocol
    let speedService: SpeedServiceProtocol
    let audioSessionService: AudioSessionService
    let storageService: StorageServiceProtocol
    let videoEditorService: VideoEditorService
    let shareService: ShareService
    let activeVideoCodec: VideoCodec
    let clipsLibraryRefreshController: ClipsLibraryRefreshController

    init(
        database: DatabaseManagerProtocol,
        cameraService: CameraService,
        locationService: LocationServiceProtocol,
        speedService: SpeedServiceProtocol,
        audioSessionService: AudioSessionService,
        storageService: StorageServiceProtocol,
        videoEditorService: VideoEditorService,
        shareService: ShareService,
        activeVideoCodec: VideoCodec,
        clipsLibraryRefreshController: ClipsLibraryRefreshController = ClipsLibraryRefreshController()
    ) {
        self.database = database
        self.cameraService = cameraService
        self.locationService = locationService
        self.speedService = speedService
        self.audioSessionService = audioSessionService
        self.storageService = storageService
        self.videoEditorService = videoEditorService
        self.shareService = shareService
        self.activeVideoCodec = activeVideoCodec
        self.clipsLibraryRefreshController = clipsLibraryRefreshController
    }

    convenience init() throws {
        let database = try DatabaseManager()
        let activeCodec = VideoCodecDetector.preferredCodecForRecording()
        UserDefaults.standard.set(activeCodec.rawValue, forKey: "blackbox.activeVideoCodec")
        self.init(
            database: database,
            cameraService: CameraService(),
            locationService: LocationService(),
            speedService: SpeedService(),
            audioSessionService: AudioSessionService(),
            storageService: StorageService(database: database),
            videoEditorService: VideoEditorService(),
            shareService: ShareService(),
            activeVideoCodec: activeCodec,
            clipsLibraryRefreshController: ClipsLibraryRefreshController()
        )
    }

    func makeHomeViewModel() -> HomeViewModel {
        HomeViewModel(
            database: database,
            storageService: storageService
        )
    }

    func makeActiveSessionViewModel() -> ActiveSessionViewModel {
        ActiveSessionViewModel(
            cameraService: cameraService,
            locationService: locationService,
            speedService: speedService,
            audioSessionService: audioSessionService,
            storageService: storageService,
            database: database,
            activeVideoCodec: activeVideoCodec
        )
    }

    func makeSessionSummaryViewModel(sessionId: String) -> SessionSummaryViewModel {
        SessionSummaryViewModel(
            sessionId: sessionId,
            database: database,
            storageService: storageService
        )
    }

    func makeVideoPlayerViewModel(sessionId: String) -> VideoPlayerViewModel {
        VideoPlayerViewModel(
            sessionId: sessionId,
            database: database
        )
    }

    func makeVideoPlayerViewModel(clipId: String) -> VideoPlayerViewModel {
        VideoPlayerViewModel(
            clipId: clipId,
            database: database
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

    func makeSessionMergeEntryViewModel(sessionId: String) -> SessionMergeEntryViewModel {
        SessionMergeEntryViewModel(
            sessionId: sessionId,
            database: database,
            videoEditorService: videoEditorService,
            clipsLibraryRefreshController: clipsLibraryRefreshController
        )
    }

    func makeSavedClipsViewModel() -> SavedClipsViewModel {
        SavedClipsViewModel(
            database: database,
            videoEditorService: videoEditorService,
            storageService: storageService,
            clipsLibraryRefreshController: clipsLibraryRefreshController
        )
    }

    func makeSessionHistoryViewModel() -> SessionHistoryViewModel {
        SessionHistoryViewModel(
            database: database,
            storageService: storageService
        )
    }
}
