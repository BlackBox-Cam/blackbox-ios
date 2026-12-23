import CoreLocation
import Foundation

/// Selects trace fixes while leaving the live speed and legacy checkpoint streams independent.
nonisolated struct TripTraceSampler: Sendable {
    private static let maximumAccuracyMetres = 35.0
    private static let maximumFixAge: TimeInterval = 15
    private static let gapInterval: TimeInterval = 15
    private static let maximumTravelSpeed = 75.0
    private static let movingSpeedThreshold = 1.0

    private var earliestTimestamp: Date
    private var lastTrusted: CLLocation?
    private var lastRetained: CLLocation?
    private var lastRetainedWasMoving = false
    private var stationaryWitnessRetained = false
    private var lastRetainedCourse: CLLocationDirection?
    private var nextBoundary: TripTraceFix.Boundary?
    private(set) var isPaused = false

    init(startingAt start: Date, recoveringFrom interruption: Bool = false) {
        earliestTimestamp = start
        if interruption {
            isPaused = true
            nextBoundary = .gpsGap
        }
    }

    mutating func noteGap() {
        if lastRetained != nil, nextBoundary != .pause {
            nextBoundary = .gpsGap
        }
        lastTrusted = nil
    }

    mutating func pause() {
        isPaused = true
    }

    mutating func resume(at start: Date) {
        guard isPaused else { return }
        isPaused = false
        earliestTimestamp = start
        stationaryWitnessRetained = false
        if lastRetained != nil {
            nextBoundary = .pause
        }
        lastTrusted = nil
    }

    var latestTrustedFix: TripTraceFix? {
        lastTrusted.map {
            TripTraceFix(timestamp: $0.timestamp, latitude: $0.coordinate.latitude,
                         longitude: $0.coordinate.longitude, accuracyMetres: $0.horizontalAccuracy,
                         speedMetresPerSecond: Self.validSpeed($0), precedingBoundary: nil)
        }
    }

    mutating func accept(_ location: CLLocation, receivedAt now: Date) -> [TripTraceFix] {
        let age = now.timeIntervalSince(location.timestamp)
        let accuracy = location.horizontalAccuracy
        guard !isPaused, location.timestamp.timeIntervalSince(earliestTimestamp) >= 0,
              (-2...Self.maximumFixAge).contains(age),
              CLLocationCoordinate2DIsValid(location.coordinate),
              (0...Self.maximumAccuracyMetres).contains(accuracy),
              lastRetained.map({ location.timestamp > $0.timestamp }) ?? true
        else { return [] }

        var distanceFromTrusted = 0.0
        var secondsSinceTrusted = 0.0
        var course = (0..<360).contains(location.course) ? location.course : nil
        if lastTrusted == nil, location.timestamp.timeIntervalSince(earliestTimestamp) > Self.gapInterval {
            nextBoundary = .gpsGap
        }
        let previousTrusted = lastTrusted
        if let lastTrusted = previousTrusted {
            secondsSinceTrusted = location.timestamp.timeIntervalSince(lastTrusted.timestamp)
            guard secondsSinceTrusted > 0 else { return [] }
            if secondsSinceTrusted > Self.gapInterval {
                nextBoundary = .gpsGap
            } else {
                distanceFromTrusted = location.distance(from: lastTrusted)
                let tolerance = accuracy + lastTrusted.horizontalAccuracy
                guard distanceFromTrusted <= Self.maximumTravelSpeed * secondsSinceTrusted + tolerance else {
                    return []
                }
                if course == nil, distanceFromTrusted >= max(8, accuracy) {
                    course = Self.bearing(from: lastTrusted.coordinate, to: location.coordinate)
                }
            }
        }

        let speed = Self.validSpeed(location)
        var moving = speed.map { $0 >= Self.movingSpeedThreshold }
            ?? (secondsSinceTrusted > 0 && distanceFromTrusted > max(8, accuracy))
        lastTrusted = location

        var fixes: [TripTraceFix] = []
        if let lastRetained, nextBoundary == nil {
            let elapsed = location.timestamp.timeIntervalSince(lastRetained.timestamp)
            let displacement = location.distance(from: lastRetained)
            let moved = displacement > max(8, accuracy, lastRetained.horizontalAccuracy)
            moving = moving || moved
            let interval: TimeInterval = (speed ?? 0) >= 15 ? 2 : 5
            let inferredSpeed = secondsSinceTrusted > 0 ? distanceFromTrusted / secondsSinceTrusted : 0
            let turned = moving && elapsed >= 1 && (speed ?? inferredSpeed) >= 3
                && Self.courseChanged(from: lastRetainedCourse, to: course)
            let confirmsStationary = !moving && !lastRetainedWasMoving && !stationaryWitnessRetained
                && elapsed >= interval
            guard moving != lastRetainedWasMoving || turned || (moving && elapsed >= interval) || confirmsStationary
            else { return [] }
            // Keep the point just before a turn so the next segment does not cut the corner.
            if turned, let previousTrusted, previousTrusted.timestamp > lastRetained.timestamp,
               previousTrusted.distance(from: lastRetained) > max(8, previousTrusted.horizontalAccuracy) {
                fixes.append(retain(previousTrusted, speed: Self.validSpeed(previousTrusted), moving: true))
            }
            stationaryWitnessRetained = confirmsStationary
        } else {
            stationaryWitnessRetained = false
        }

        lastRetainedCourse = course
        fixes.append(retain(location, speed: speed, moving: moving))
        return fixes
    }

    mutating func retainEndpoint() -> TripTraceFix? {
        guard !isPaused, let lastRetained, let lastTrusted,
              lastTrusted.timestamp > lastRetained.timestamp,
              lastTrusted.distance(from: lastRetained) > max(8, lastTrusted.horizontalAccuracy, lastRetained.horizontalAccuracy)
        else { return nil }

        return retain(lastTrusted, speed: Self.validSpeed(lastTrusted), moving: true)
    }

    func hasUnresolvedCoverage(at time: Date) -> Bool {
        !isPaused && time.timeIntervalSince(lastTrusted?.timestamp ?? earliestTimestamp) > Self.gapInterval
    }

    private mutating func retain(_ location: CLLocation, speed: Double?, moving: Bool) -> TripTraceFix {
        let fix = TripTraceFix(
            timestamp: location.timestamp,
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude,
            accuracyMetres: location.horizontalAccuracy,
            speedMetresPerSecond: speed,
            precedingBoundary: nextBoundary,
            isStationary: !moving
        )
        nextBoundary = nil
        lastRetained = location
        lastRetainedWasMoving = moving
        return fix
    }

    private static func validSpeed(_ location: CLLocation) -> Double? {
        location.speed.isFinite && location.speed >= 0 ? location.speed : nil
    }

    private static func courseChanged(from previous: CLLocationDirection?, to current: CLLocationDirection?) -> Bool {
        guard let previous, let current else { return false }
        let difference = abs(current - previous)
        return min(difference, 360 - difference) >= 35
    }

    private static func bearing(
        from origin: CLLocationCoordinate2D,
        to destination: CLLocationCoordinate2D
    ) -> CLLocationDirection {
        let latitude = origin.latitude * .pi / 180
        let destinationLatitude = destination.latitude * .pi / 180
        let deltaLongitude = (destination.longitude - origin.longitude) * .pi / 180
        let y = sin(deltaLongitude) * cos(destinationLatitude)
        let x = cos(latitude) * sin(destinationLatitude) - sin(latitude) * cos(destinationLatitude) * cos(deltaLongitude)
        return (atan2(y, x) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
    }
}
