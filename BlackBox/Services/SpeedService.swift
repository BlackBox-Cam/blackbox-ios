import CoreLocation
import Observation

@MainActor
@Observable
final class SpeedService: SpeedServiceProtocol {
    private(set) var currentSpeedKmh: Double = 0
    private(set) var currentSpeedFormatted: String = "0"
    private(set) var topSpeedKmh: Double = 0

    private let usesMph: Bool

    init(usesMph: Bool = false) {
        self.usesMph = usesMph
    }

    func update(from location: CLLocation) {
        let speedKmh = max(0, location.speed * 3.6)
        currentSpeedKmh = speedKmh

        if speedKmh > topSpeedKmh {
            topSpeedKmh = speedKmh
        }

        let displaySpeed = usesMph ? speedKmh * 0.621371 : speedKmh
        currentSpeedFormatted = displaySpeed.formatted(
            .number
                .precision(.fractionLength(0))
                .rounded(rule: .toNearestOrAwayFromZero)
        )
    }

    func reset() {
        currentSpeedKmh = 0
        currentSpeedFormatted = "0"
        topSpeedKmh = 0
    }
}
