import Foundation

nonisolated struct PlannedTripDwell {
    static let radius = 150.0
    private var firstInside: ContinuousClock.Instant?
    private var previousFix: Date?

    mutating func accepts(
        distance: Double, accuracy: Double, speed: Double,
        fixTime: Date, now: Date, clock: ContinuousClock.Instant, arrival: Bool
    ) -> Bool {
        guard (0...40).contains(accuracy), (0...10).contains(now.timeIntervalSince(fixTime)),
              previousFix.map({ fixTime > $0 }) ?? true else { return false }
        if let previousFix, fixTime.timeIntervalSince(previousFix) > 5 {
            firstInside = nil
        }
        previousFix = fixTime
        guard distance + accuracy <= Self.radius, !arrival || (0...4).contains(speed) else {
            firstInside = nil
            return false
        }
        if let firstInside { return firstInside.duration(to: clock) >= .seconds(8) }
        firstInside = clock
        return false
    }
}
