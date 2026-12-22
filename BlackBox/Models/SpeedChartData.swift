import Foundation

/// A drive's saved GPS points for the Speed over time chart, with speeds in the user's unit.
/// Every point is kept, so each dot on the chart can be selected and its details shown.
struct SpeedChartData: Equatable {
    struct Point: Identifiable, Equatable {
        /// Position in `points`, from 0.
        let id: Int
        let time: Date
        /// In the user's speed unit, never negative.
        let speed: Double
        let latitude: Double
        let longitude: Double
        let accuracyMetres: Double
        /// `nil` when the phone didn't report an altitude.
        let altitudeMetres: Double?
        /// Signal was lost, so this repeats the last good fix.
        let isEstimated: Bool
    }

    let points: [Point]
    /// Index of the fastest point.
    let peakIndex: Int
    let averageSpeed: Double
    let unitLabel: String

    var peak: Point { points[peakIndex] }
    var start: Date { points[0].time }
    var end: Date { points[points.count - 1].time }
    /// Seconds from the first point to the last, at least 1 so the chart always has width.
    var duration: TimeInterval { max(1, end.timeIntervalSince(start)) }

    /// Builds chart data from a drive's location points, or `nil` with fewer than two points.
    static func make(
        from locationPoints: [LocationPoint],
        averageSpeedKmh: Double,
        usesMph: Bool,
        unitLabel: String
    ) -> SpeedChartData? {
        let factor = usesMph ? 0.621371 : 1
        let sorted = locationPoints.sorted { $0.timestamp < $1.timestamp }
        guard sorted.count >= 2 else { return nil }

        let points = sorted.enumerated().map { index, point in
            Point(
                id: index,
                time: point.timestamp,
                speed: max(0, point.speedKmh) * factor,
                latitude: point.latitude,
                longitude: point.longitude,
                accuracyMetres: point.accuracyMetres,
                altitudeMetres: point.altitudeMetres,
                isEstimated: point.isEstimated
            )
        }
        let peakIndex = points.indices.max { points[$0].speed < points[$1].speed } ?? 0

        return SpeedChartData(
            points: points,
            peakIndex: peakIndex,
            averageSpeed: averageSpeedKmh * factor,
            unitLabel: unitLabel
        )
    }

    /// Seconds from the start of the drive to `point`.
    func offset(of point: Point) -> TimeInterval {
        point.time.timeIntervalSince(start)
    }

    /// The last good fix an estimated point repeats, or `nil` if there is none before it.
    func lastGoodFix(before index: Int) -> Point? {
        points[..<index].last { !$0.isEstimated }
    }

    /// The point nearest `offset` seconds from the start, among those inside `window`.
    func nearestPoint(to offset: TimeInterval, in window: ClosedRange<TimeInterval>) -> Point? {
        points
            .filter { (window.lowerBound - 1)...(window.upperBound + 1) ~= self.offset(of: $0) }
            .min { abs(self.offset(of: $0) - offset) < abs(self.offset(of: $1) - offset) }
    }
}
