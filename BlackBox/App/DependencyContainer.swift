import Foundation

@MainActor
final class DependencyContainer {
    let database: DatabaseManagerProtocol
    let cameraService: CameraService
    let locationService: LocationServiceProtocol
    let speedService: SpeedServiceProtocol
    let audioSessionService: AudioSessionService
    let storageService: StorageServiceProtocol
    let videoEditorService: VideoEditorService
    let activeVideoCodec: VideoCodec

    init(
        database: DatabaseManagerProtocol,
        cameraService: CameraService,
        locationService: LocationServiceProtocol,
        speedService: SpeedServiceProtocol,
        audioSessionService: AudioSessionService,
        storageService: StorageServiceProtocol,
        videoEditorService: VideoEditorService,
        activeVideoCodec: VideoCodec
    ) {
        self.database = database
        self.cameraService = cameraService
        self.locationService = locationService
        self.speedService = speedService
        self.audioSessionService = audioSessionService
        self.storageService = storageService
        self.videoEditorService = videoEditorService
        self.activeVideoCodec = activeVideoCodec
    }

    convenience init() throws {
        let activeCodec = VideoCodecDetector.preferredCodecForRecording()
        UserDefaults.standard.set(activeCodec.rawValue, forKey: "blackbox.activeVideoCodec")
        try self.init(
            database: DatabaseManager(),
            cameraService: CameraService(),
            locationService: LocationService(),
            speedService: SpeedService(),
            audioSessionService: AudioSessionService(),
            storageService: StorageService(),
            videoEditorService: VideoEditorService(),
            activeVideoCodec: activeCodec
        )
    }

    // Factory methods for ViewModels will be added as features are built:
    // func makeHomeViewModel() -> HomeViewModel { ... }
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
            videoEditorService: videoEditorService
        )
    }

    func makeSessionMergeEntryViewModel(sessionId: String) -> SessionMergeEntryViewModel {
        SessionMergeEntryViewModel(
            sessionId: sessionId,
            database: database,
            videoEditorService: videoEditorService
        )
    }

    func makeSavedClipsViewModel() -> SavedClipsViewModel {
        SavedClipsViewModel(
            database: database,
            videoEditorService: videoEditorService,
            storageService: storageService
        )
    }
    // func makeSessionHistoryViewModel() -> SessionHistoryViewModel { ... }
}
