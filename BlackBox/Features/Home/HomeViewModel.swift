import Foundation
import Observation

@MainActor
@Observable
final class HomeViewModel {
    private(set) var lastSession: Loadable<Session?> = .idle
    private(set) var totalStorageUsedBytes: Int64 = 0

    private let database: DatabaseManagerProtocol
    private let storageService: StorageServiceProtocol

    @ObservationIgnored private var loadTask: Task<Void, Never>?

    init(
        database: DatabaseManagerProtocol,
        storageService: StorageServiceProtocol
    ) {
        self.database = database
        self.storageService = storageService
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

    var isStorageWarning: Bool {
        guard let storageUsageFraction else { return false }
        return storageUsageFraction >= 0.9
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
                try Task.checkCancellation()

                self.totalStorageUsedBytes = totalUsedBytes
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
