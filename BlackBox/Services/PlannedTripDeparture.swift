import Foundation

/// An armed automatic trip starts when you drive off from its start: once you've been inside
/// the start area, two accurate fixes at least two seconds apart, both clearly outside it.
nonisolated struct PlannedTripDeparture {
    private(set) var hasBeenInside = false
    private var firstOutside: Date?

    /// Region monitoring, or a fix, says you're at the start.
    mutating func noteInside() {
        hasBeenInside = true
        firstOutside = nil
    }

    /// Whether this fix completes the departure. `distance` is to the start, in metres.
    mutating func accepts(distance: Double, accuracy: Double, fixTime: Date, now: Date) -> Bool {
        guard accuracy >= 0, (0...10).contains(now.timeIntervalSince(fixTime)) else { return false }
        let radius = PlannedTripDwell.radius
        if distance <= radius, accuracy <= 100 {
            noteInside()
            return false
        }
        guard hasBeenInside, accuracy <= 40, distance - accuracy > radius else { return false }
        guard let firstOutside else {
            self.firstOutside = fixTime
            return false
        }
        return fixTime.timeIntervalSince(firstOutside) >= 2
    }
}
