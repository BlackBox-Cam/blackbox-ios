import Foundation
import Observation

@MainActor
@Observable
final class SettingsViewModel: ThermalWarningPresenting {
    private let thermalMonitor: ThermalMonitorProtocol

    init(thermalMonitor: ThermalMonitorProtocol) {
        self.thermalMonitor = thermalMonitor
    }

    var thermalWarningMonitor: ThermalMonitorProtocol {
        thermalMonitor
    }
}
