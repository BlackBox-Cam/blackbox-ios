import Foundation

@MainActor
final class DependencyContainer {
    let database: DatabaseManagerProtocol
    let cameraService: CameraService
    let audioSessionService: AudioSessionService
    let storageService: StorageServiceProtocol
    let activeVideoCodec: VideoCodec

    init(
        database: DatabaseManagerProtocol,
        cameraService: CameraService,
        audioSessionService: AudioSessionService,
        storageService: StorageServiceProtocol,
        activeVideoCodec: VideoCodec
    ) {
        self.database = database
        self.cameraService = cameraService
        self.audioSessionService = audioSessionService
        self.storageService = storageService
        self.activeVideoCodec = activeVideoCodec
    }

    convenience init() throws {
        let activeCodec = VideoCodecDetector.preferredCodecForRecording()
        UserDefaults.standard.set(activeCodec.rawValue, forKey: "blackbox.activeVideoCodec")
        try self.init(
            database: DatabaseManager(),
            cameraService: CameraService(),
            audioSessionService: AudioSessionService(),
            storageService: StorageService(),
            activeVideoCodec: activeCodec
        )
    }

    // Factory methods for ViewModels will be added as features are built:
    // func makeHomeViewModel() -> HomeViewModel { ... }
    func makeActiveSessionViewModel() -> ActiveSessionViewModel {
        ActiveSessionViewModel(
            cameraService: cameraService,
            audioSessionService: audioSessionService,
            storageService: storageService,
            database: database,
            activeVideoCodec: activeVideoCodec
        )
    }
    // func makeSessionSummaryViewModel(sessionId: String) -> SessionSummaryViewModel { ... }
    // func makeSessionHistoryViewModel() -> SessionHistoryViewModel { ... }
}
