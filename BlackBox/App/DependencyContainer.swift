import Foundation

@MainActor
final class DependencyContainer {
    let database: DatabaseManagerProtocol
    let cameraService: CameraService

    init(
        database: DatabaseManagerProtocol,
        cameraService: CameraService
    ) {
        self.database = database
        self.cameraService = cameraService
    }

    convenience init() throws {
        try self.init(
            database: DatabaseManager(),
            cameraService: CameraService()
        )
    }

    // Factory methods for ViewModels will be added as features are built:
    // func makeHomeViewModel() -> HomeViewModel { ... }
    func makeActiveSessionViewModel() -> ActiveSessionViewModel {
        ActiveSessionViewModel(cameraService: cameraService)
    }
    // func makeSessionSummaryViewModel(sessionId: String) -> SessionSummaryViewModel { ... }
    // func makeSessionHistoryViewModel() -> SessionHistoryViewModel { ... }
}
