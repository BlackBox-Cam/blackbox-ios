import CoreLocation
import Observation

@MainActor
@Observable
final class SpeedService: SpeedServiceProtocol {
    private(set) var currentSpeedKmh: Double = 0
    private(set) var currentSpeedFormatted: String = "0"
    private(set) var topSpeedKmh: Double = 0

    private var usesMph: Bool

    init(usesMph: Bool = false) {
        self.usesMph = usesMph
    }

    func update(from location: CLLocation) {
        let speedKmh = max(0, location.speed * 3.6)
        currentSpeedKmh = speedKmh

        if speedKmh > topSpeedKmh {
            topSpeedKmh = speedKmh
        }

        currentSpeedFormatted = formattedSpeed(for: speedKmh)
    }

    func reset() {
        currentSpeedKmh = 0
        currentSpeedFormatted = "0"
        topSpeedKmh = 0
    }

    func setUsesMph(_ usesMph: Bool) {
        self.usesMph = usesMph
        currentSpeedFormatted = formattedSpeed(for: currentSpeedKmh)
    }

    private func formattedSpeed(for speedKmh: Double) -> String {
        let displaySpeed = usesMph ? speedKmh * 0.621371 : speedKmh
        return displaySpeed.formatted(
            .number
                .precision(.fractionLength(0))
                .rounded(rule: .toNearestOrAwayFromZero)
        )
    }
}
