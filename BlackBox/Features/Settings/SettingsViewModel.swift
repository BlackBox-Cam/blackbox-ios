import Foundation
import Observation

@MainActor
@Observable
final class SettingsViewModel: ThermalWarningPresenting {
    /// Space used, split into drives and clips; `nil` until loaded or if it can't be read.
    private(set) var storageBreakdown: StorageBreakdown?

    private let thermalMonitor: ThermalMonitorProtocol
    private let storageService: StorageServiceProtocol
    private let sessionLibraryRefreshController: SessionLibraryRefreshController
    private let clipsLibraryRefreshController: ClipsLibraryRefreshController

    init(
        thermalMonitor: ThermalMonitorProtocol,
        storageService: StorageServiceProtocol,
        sessionLibraryRefreshController: SessionLibraryRefreshController,
        clipsLibraryRefreshController: ClipsLibraryRefreshController
    ) {
        self.thermalMonitor = thermalMonitor
        self.storageService = storageService
        self.sessionLibraryRefreshController = sessionLibraryRefreshController
        self.clipsLibraryRefreshController = clipsLibraryRefreshController
    }

    var thermalWarningMonitor: ThermalMonitorProtocol {
        thermalMonitor
    }

    /// Changes whenever a drive or clip is saved or deleted, so the block can reload.
    var libraryRevision: String {
        "\(sessionLibraryRefreshController.revision)-\(clipsLibraryRefreshController.revision)"
    }

    func loadStorage() async {
        storageBreakdown = try? await storageService.storageBreakdown()
    }
}
