import Foundation

@MainActor
protocol ThermalMonitorProtocol {
    var thermalState: ProcessInfo.ThermalState { get }
    var shouldThrottle: Bool { get }
    var shouldWarn: Bool { get }

    func startMonitoring()
    func stopMonitoring()
}
