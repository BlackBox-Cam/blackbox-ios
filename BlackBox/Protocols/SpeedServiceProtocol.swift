import CoreLocation

@MainActor
protocol SpeedServiceProtocol {
    var currentSpeedKmh: Double { get }
    var currentSpeedFormatted: String { get }
    var topSpeedKmh: Double { get }

    func update(from location: CLLocation)
    func reset()
    func setUsesMph(_ usesMph: Bool)
}
