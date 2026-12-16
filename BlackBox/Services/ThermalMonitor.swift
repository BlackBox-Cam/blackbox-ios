import Foundation
import Observation

@MainActor
@Observable
final class ThermalMonitor: ThermalMonitorProtocol {
    private(set) var thermalState: ProcessInfo.ThermalState = .nominal
    private(set) var activeWarningState: ThermalWarningState?

    var shouldThrottle: Bool {
        thermalState == .serious || thermalState == .critical
    }

    var shouldWarn: Bool {
        thermalState == .critical
    }

    var shouldShowAppWideWarning: Bool {
        guard let activeWarningState else { return false }
        return !dismissedWarningIDs.contains(activeWarningState.id)
    }

    private var observerTask: Task<Void, Never>?
    private var activeThermalWarningState: ThermalWarningState?
    private var activeSystemPressureWarningState: ThermalWarningState?
    private var dismissedWarningIDs: Set<UUID> = []

    func startMonitoring() {
        thermalState = ProcessInfo.processInfo.thermalState
        synchronizeWarningState()
        observerTask?.cancel()
        observerTask = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(
                named: ProcessInfo.thermalStateDidChangeNotification
            ) {
                guard let self else { return }
                self.thermalState = ProcessInfo.processInfo.thermalState
                self.synchronizeWarningState()
            }
        }
    }

    func stopMonitoring() {
        observerTask?.cancel()
        observerTask = nil
    }

    func dismissCurrentWarning() {
        guard let activeWarningState else { return }
        dismissedWarningIDs.insert(activeWarningState.id)
    }

    func beginSystemPressureWarning() {
        if activeSystemPressureWarningState == nil {
            activeSystemPressureWarningState = ThermalWarningState(
                kind: .systemPressure
            )
        }
        synchronizeWarningState()
    }

    func endSystemPressureWarning() {
        activeSystemPressureWarningState = nil
        synchronizeWarningState()
    }

    private func synchronizeWarningState() {
        activeThermalWarningState = nextThermalWarningState(
            current: activeThermalWarningState
        )
        activeWarningState = activeSystemPressureWarningState ?? activeThermalWarningState
    }

    private func nextThermalWarningState(
        current: ThermalWarningState?
    ) -> ThermalWarningState? {
        let kind: ThermalWarningState.Kind? = switch thermalState {
        case .nominal, .fair:
            nil
        case .serious:
            .thermalElevated
        case .critical:
            .thermalCritical
        @unknown default:
            nil
        }

        guard let kind else { return nil }

        if current?.kind == kind {
            return current
        }

        return ThermalWarningState(
            kind: kind,
            thermalState: thermalState
        )
    }

    isolated deinit {
        observerTask?.cancel()
    }
}
