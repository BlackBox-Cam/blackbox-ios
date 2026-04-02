import CoreLocation

@MainActor
protocol LocationServiceProtocol {
    var currentLocation: CLLocation? { get }
    var authorizationStatus: CLAuthorizationStatus { get }

    func requestPermission()
    func startUpdating()
    func stopUpdating()
}
