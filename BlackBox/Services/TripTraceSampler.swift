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
    private var lastRetainedCourse: CLLocationDirection?
    private var nextBoundary: TripTraceFix.Boundary?
    private(set) var isPaused = false

    init(startingAt start: Date) {
        earliestTimestamp = start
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
        if lastRetained != nil {
            nextBoundary = .pause
        }
        lastTrusted = nil
    }

    mutating func accept(_ location: CLLocation, receivedAt now: Date) -> TripTraceFix? {
        let age = now.timeIntervalSince(location.timestamp)
        let accuracy = location.horizontalAccuracy
        guard !isPaused, location.timestamp >= earliestTimestamp,
              (-2...Self.maximumFixAge).contains(age),
              CLLocationCoordinate2DIsValid(location.coordinate),
              (0...Self.maximumAccuracyMetres).contains(accuracy),
              lastRetained.map({ location.timestamp > $0.timestamp }) ?? true
        else { return nil }

        var distanceFromTrusted = 0.0
        var secondsSinceTrusted = 0.0
        var course = (0..<360).contains(location.course) ? location.course : nil
        if let lastTrusted {
            secondsSinceTrusted = location.timestamp.timeIntervalSince(lastTrusted.timestamp)
            guard secondsSinceTrusted > 0 else { return nil }
            if secondsSinceTrusted > Self.gapInterval {
                nextBoundary = .gpsGap
            } else {
                distanceFromTrusted = location.distance(from: lastTrusted)
                let tolerance = accuracy + lastTrusted.horizontalAccuracy
                guard distanceFromTrusted <= Self.maximumTravelSpeed * secondsSinceTrusted + tolerance else {
                    return nil
                }
                if course == nil, distanceFromTrusted >= max(8, accuracy) {
                    course = Self.bearing(from: lastTrusted.coordinate, to: location.coordinate)
                }
            }
        }

        let speed = location.speed.isFinite && location.speed >= 0 ? location.speed : nil
        let moving = speed.map { $0 >= Self.movingSpeedThreshold }
            ?? (secondsSinceTrusted > 0 && distanceFromTrusted > max(8, accuracy))
        lastTrusted = location

        if let lastRetained, nextBoundary == nil {
            let elapsed = location.timestamp.timeIntervalSince(lastRetained.timestamp)
            let displacement = location.distance(from: lastRetained)
            let moved = displacement > max(8, accuracy, lastRetained.horizontalAccuracy)
            let interval: TimeInterval = (speed ?? 0) >= 15 ? 2 : 5
            let inferredSpeed = secondsSinceTrusted > 0 ? distanceFromTrusted / secondsSinceTrusted : 0
            let turned = moving && elapsed >= 1 && (speed ?? inferredSpeed) >= 3
                && Self.courseChanged(from: lastRetainedCourse, to: course)
            guard moving != lastRetainedWasMoving || turned || ((moving || moved) && elapsed >= interval)
            else { return nil }
        }

        lastRetainedCourse = course
        return retain(location, speed: speed, moving: moving)
    }

    mutating func retainEndpoint() -> TripTraceFix? {
        guard !isPaused, let lastRetained, let lastTrusted,
              lastTrusted.timestamp > lastRetained.timestamp,
              lastTrusted.distance(from: lastRetained) > max(8, lastTrusted.horizontalAccuracy)
        else { return nil }

        let speed = lastTrusted.speed.isFinite && lastTrusted.speed >= 0 ? lastTrusted.speed : nil
        return retain(lastTrusted, speed: speed, moving: lastRetainedWasMoving)
    }

    private mutating func retain(_ location: CLLocation, speed: Double?, moving: Bool) -> TripTraceFix {
        let fix = TripTraceFix(
            timestamp: location.timestamp,
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude,
            accuracyMetres: location.horizontalAccuracy,
            speedMetresPerSecond: speed,
            precedingBoundary: nextBoundary
        )
        nextBoundary = nil
        lastRetained = location
        lastRetainedWasMoving = moving
        return fix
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
