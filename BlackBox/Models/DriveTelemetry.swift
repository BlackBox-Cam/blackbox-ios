import CoreLocation

/// Speed, distance so far and top speed so far at any moment of a drive, from its location
/// points. Used by the player's stats and footage stamp.
struct DriveTelemetry {
    struct Reading: Equatable {
        let speedKmh: Double
        let distanceMetres: Double
        let topSpeedKmh: Double
    }

    private let timestamps: [Date]
    private let readings: [Reading]

    init(points: [LocationPoint]) {
        let sorted = points.sorted { $0.timestamp < $1.timestamp }
        var distance = 0.0
        var topSpeed = 0.0
        var previousLocation: CLLocation?
        var readings: [Reading] = []
        readings.reserveCapacity(sorted.count)

        for point in sorted {
            let location = CLLocation(latitude: point.latitude, longitude: point.longitude)
            if let previousLocation {
                distance += location.distance(from: previousLocation)
            }
            previousLocation = location

            let speed = max(point.speedKmh, 0)
            topSpeed = max(topSpeed, speed)
            readings.append(Reading(speedKmh: speed, distanceMetres: distance, topSpeedKmh: topSpeed))
        }

        timestamps = sorted.map(\.timestamp)
        self.readings = readings
    }

    var isEmpty: Bool {
        readings.isEmpty
    }

    /// The latest reading at or before `date`; `nil` before the first location point.
    func reading(at date: Date) -> Reading? {
        var low = 0
        var high = timestamps.count - 1
        var match: Int?

        while low <= high {
            let middle = (low + high) / 2
            if date.timeIntervalSince(timestamps[middle]) >= 0 {
                match = middle
                low = middle + 1
            } else {
                high = middle - 1
            }
        }

        return match.map { readings[$0] }
    }
}
