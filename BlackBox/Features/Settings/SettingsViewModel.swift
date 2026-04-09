import Foundation
import Observation

@MainActor
@Observable
final class SettingsViewModel {
    private let thermalMonitor: ThermalMonitorProtocol

    init(thermalMonitor: ThermalMonitorProtocol) {
        self.thermalMonitor = thermalMonitor
    }

    var activeThermalWarningState: ThermalWarningState? {
        guard thermalMonitor.shouldShowAppWideWarning else { return nil }
        return thermalMonitor.activeWarningState
    }

    func dismissThermalWarning() {
        thermalMonitor.dismissCurrentWarning()
    }
}
