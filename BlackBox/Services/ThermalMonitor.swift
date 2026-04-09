import Foundation
import Observation

@MainActor
@Observable
final class ThermalMonitor: ThermalMonitorProtocol {
    private(set) var thermalState: ProcessInfo.ThermalState = .nominal

    var shouldThrottle: Bool {
        thermalState == .serious || thermalState == .critical
    }

    var shouldWarn: Bool {
        thermalState == .critical
    }

    private var observerTask: Task<Void, Never>?

    func startMonitoring() {
        thermalState = ProcessInfo.processInfo.thermalState
        observerTask?.cancel()
        observerTask = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(
                named: ProcessInfo.thermalStateDidChangeNotification
            ) {
                guard let self else { return }
                self.thermalState = ProcessInfo.processInfo.thermalState
            }
        }
    }

    func stopMonitoring() {
        observerTask?.cancel()
        observerTask = nil
    }

    isolated deinit {
        observerTask?.cancel()
    }
}
