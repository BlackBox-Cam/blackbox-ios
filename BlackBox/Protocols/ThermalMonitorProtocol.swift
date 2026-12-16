import Foundation

@MainActor
protocol ThermalMonitorProtocol {
    var thermalState: ProcessInfo.ThermalState { get }
    var shouldThrottle: Bool { get }
    var shouldWarn: Bool { get }
    var activeWarningState: ThermalWarningState? { get }
    var shouldShowAppWideWarning: Bool { get }

    func startMonitoring()
    func stopMonitoring()
    func dismissCurrentWarning()
    func beginSystemPressureWarning()
    func endSystemPressureWarning()
}
