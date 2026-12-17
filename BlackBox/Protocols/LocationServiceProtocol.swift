import CoreLocation

@MainActor
protocol LocationServiceProtocol {
    var currentLocation: CLLocation? { get }
    var authorizationStatus: CLAuthorizationStatus { get }

    func traceLocations() -> AsyncStream<LocationTraceUpdate>
    func requestPermission()
    func startUpdating()
    func stopUpdating()
}
