import Foundation

@MainActor
protocol ThermalWarningPresenting {
    var thermalWarningMonitor: ThermalMonitorProtocol { get }
}

extension ThermalWarningPresenting {
    var activeThermalWarningState: ThermalWarningState? {
        guard thermalWarningMonitor.shouldShowAppWideWarning else { return nil }
        return thermalWarningMonitor.activeWarningState
    }

    func dismissThermalWarning() {
        thermalWarningMonitor.dismissCurrentWarning()
    }
}
