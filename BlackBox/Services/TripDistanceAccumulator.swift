import CoreLocation

/// Reduces accepted fixes independently of batch boundaries.
nonisolated struct TripDistanceAccumulator: Sendable {
    private(set) var lastFix: TripTraceFix?
    private var metres = 0.0
    private var hasMeasuredSection = false
    private var hasGPSGap = false

    mutating func append(_ fix: TripTraceFix) {
        if let previous = lastFix {
            guard fix.timestamp > previous.timestamp else { return }
            if fix.precedingBoundary == nil {
                hasMeasuredSection = true
                if previous.isStationary != true || fix.isStationary != true {
                    let from = CLLocation(latitude: previous.latitude, longitude: previous.longitude)
                    let to = CLLocation(latitude: fix.latitude, longitude: fix.longitude)
                    metres += to.distance(from: from)
                }
            }
        }
        if fix.precedingBoundary == .gpsGap {
            hasGPSGap = true
        }
        lastFix = fix
    }

    func result(isIncomplete: Bool) -> TripDistance {
        guard hasMeasuredSection else { return .unavailable }
        return TripDistance(metres: metres, coverage: isIncomplete || hasGPSGap ? .partial : .available)
    }
}
