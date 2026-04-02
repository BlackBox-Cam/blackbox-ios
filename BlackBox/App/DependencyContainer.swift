import Foundation

@MainActor
final class DependencyContainer {
    let database: DatabaseManagerProtocol

    init(database: DatabaseManagerProtocol) {
        self.database = database
    }

    convenience init() throws {
        try self.init(database: DatabaseManager())
    }

    // Factory methods for ViewModels will be added as features are built:
    // func makeHomeViewModel() -> HomeViewModel { ... }
    // func makeActiveSessionViewModel() -> ActiveSessionViewModel { ... }
    // func makeSessionSummaryViewModel(sessionId: String) -> SessionSummaryViewModel { ... }
    // func makeSessionHistoryViewModel() -> SessionHistoryViewModel { ... }
}
