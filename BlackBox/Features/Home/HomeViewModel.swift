import Foundation
import Observation

@MainActor
@Observable
final class HomeViewModel {
    private(set) var lastSession: Loadable<Session?> = .idle
    private(set) var totalStorageUsedBytes: Int64 = 0
    private(set) var storageWarningState: StorageWarningState = .ok

    private let database: DatabaseManagerProtocol
    private let storageService: StorageServiceProtocol
    private let thermalMonitor: ThermalMonitorProtocol

    @ObservationIgnored private var loadTask: Task<Void, Never>?

    init(
        database: DatabaseManagerProtocol,
        storageService: StorageServiceProtocol,
        thermalMonitor: ThermalMonitorProtocol
    ) {
        self.database = database
        self.storageService = storageService
        self.thermalMonitor = thermalMonitor
    }

    var storageCapGB: Int? {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: "storageCapGB") == nil {
            return 20
        }

        let storedValue = defaults.integer(forKey: "storageCapGB")
        return storedValue > 0 ? storedValue : nil
    }

    var storageCapBytes: Int64? {
        guard let storageCapGB else { return nil }
        return Int64(storageCapGB) * 1_073_741_824
    }

    var storageUsageFraction: Double? {
        guard let storageCapBytes, storageCapBytes > 0 else { return nil }
        return min(Double(totalStorageUsedBytes) / Double(storageCapBytes), 1)
    }

    var remainingManagedBytes: Int64? {
        storageWarningState.remainingBytes
    }

    var isStorageWarning: Bool {
        storageWarningState.isWarning
    }

    var activeThermalWarningState: ThermalWarningState? {
        guard thermalMonitor.shouldShowAppWideWarning else { return nil }
        return thermalMonitor.activeWarningState
    }

    var shouldShowThermalWarning: Bool {
        activeThermalWarningState != nil
    }

    func onAppear() {
        guard case .idle = lastSession else { return }
        loadData(showLoadingState: true)
    }

    func refresh() {
        loadData(showLoadingState: false)
    }

    func dismissThermalWarning() {
        thermalMonitor.dismissCurrentWarning()
    }

    private func loadData(showLoadingState: Bool) {
        loadTask?.cancel()
        if showLoadingState || !isShowingLoadedState {
            lastSession = .loading
        }

        loadTask = Task { [weak self] in
            guard let self else { return }

            do {
                async let mostRecentSession = database.fetchMostRecentSession()
                async let usedBytes = storageService.totalUsedBytes()

                let session = try await mostRecentSession
                let totalUsedBytes = try await usedBytes
                let storageWarningState = try await storageService.storageWarningState()
                try Task.checkCancellation()

                self.totalStorageUsedBytes = totalUsedBytes
                self.storageWarningState = storageWarningState
                lastSession = .loaded(session)
            } catch is CancellationError {
                return
            } catch {
                lastSession = .failed(error.localizedDescription)
            }
        }
    }

    private var isShowingLoadedState: Bool {
        if case .loaded = lastSession {
            return true
        }

        return false
    }

    deinit {
        loadTask?.cancel()
    }
}
