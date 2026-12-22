import CoreLocation
import Foundation
import Observation

@MainActor
@Observable
final class HomeViewModel: ThermalWarningPresenting {
    private(set) var lastSession: Loadable<Session?> = .idle
    private(set) var totalStorageUsedBytes: Int64 = 0
    private(set) var recordingCapacity: RecordingStorageCapacity?
    private(set) var storageWarningState: StorageWarningState = .ok
    /// The last drive's route, for the card's thumbnail. `nil` until loaded, or without GPS.
    private(set) var lastRoute: RecordedRoute?

    private let database: DatabaseManagerProtocol
    private let storageService: StorageServiceProtocol
    private let thermalMonitor: ThermalMonitorProtocol
    private let locationService: LocationServiceProtocol

    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var lastRouteSessionID: String?

    init(
        database: DatabaseManagerProtocol,
        storageService: StorageServiceProtocol,
        thermalMonitor: ThermalMonitorProtocol,
        locationService: LocationServiceProtocol
    ) {
        self.database = database
        self.storageService = storageService
        self.thermalMonitor = thermalMonitor
        self.locationService = locationService
    }

    /// Home's GPS chip. Permission only: Home doesn't run location, to save battery.
    var gpsStatus: GPSStatus {
        GPSStatus.permission(locationService.authorizationStatus)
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

    var shouldShowThermalWarning: Bool {
        activeThermalWarningState != nil
    }

    var thermalWarningMonitor: ThermalMonitorProtocol {
        thermalMonitor
    }

    func onAppear() {
        guard case .idle = lastSession else { return }
        loadData(showLoadingState: true)
    }

    func refresh() {
        loadData(showLoadingState: false)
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
                let capacity = try? await storageService.recordingStorageCapacity()
                let storageWarningState = try? await storageService.storageWarningState()
                try Task.checkCancellation()

                self.totalStorageUsedBytes = totalUsedBytes
                recordingCapacity = capacity
                if let storageWarningState { self.storageWarningState = storageWarningState }
                lastSession = .loaded(session)
                await loadLastRoute(for: session)
            } catch is CancellationError {
                return
            } catch {
                lastSession = .failed(error.localizedDescription)
            }
        }
    }

    /// Loads the thumbnail route once per drive; a failed load just leaves the placeholder.
    private func loadLastRoute(for session: Session?) async {
        guard session?.id != lastRouteSessionID else { return }
        guard let session else {
            lastRoute = nil
            lastRouteSessionID = nil
            return
        }
        let route = try? await RecordedRouteLoader(database: database).load(session)
        guard !Task.isCancelled else { return }
        lastRoute = route
        lastRouteSessionID = session.id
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
