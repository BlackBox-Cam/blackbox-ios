import Foundation

/// A drive's speed over time, in the user's speed unit, for the Speed over time chart.
struct SpeedChartData: Equatable {
    struct Sample: Identifiable, Equatable {
        let time: Date
        let speed: Double

        var id: Date { time }
    }

    /// Enough points for a smooth line on a phone; more only costs drawing time.
    static let maximumSampleCount = 240

    let samples: [Sample]
    /// The fastest moment, kept exactly even when samples are averaged.
    let peak: Sample
    let averageSpeed: Double
    let start: Date
    let end: Date
    let unitLabel: String

    /// Builds chart data from a drive's location points, or `nil` with fewer than two points.
    /// Estimated points (dead reckoning between fixes) are kept so the line has no gaps.
    static func make(
        from points: [LocationPoint],
        averageSpeedKmh: Double,
        usesMph: Bool,
        unitLabel: String
    ) -> SpeedChartData? {
        let factor = usesMph ? 0.621371 : 1
        let sorted = points.sorted { $0.timestamp < $1.timestamp }
        guard sorted.count >= 2,
              let first = sorted.first,
              let last = sorted.last,
              let fastest = sorted.max(by: { $0.speedKmh < $1.speedKmh })
        else { return nil }

        let peak = Sample(time: fastest.timestamp, speed: max(0, fastest.speedKmh) * factor)
        var samples = bucketed(sorted, factor: factor)
        if !samples.contains(peak) {
            samples.removeAll { $0.time == peak.time }
            let index = samples.firstIndex { $0.time > peak.time } ?? samples.endIndex
            samples.insert(peak, at: index)
        }

        return SpeedChartData(
            samples: samples,
            peak: peak,
            averageSpeed: averageSpeedKmh * factor,
            start: first.timestamp,
            end: last.timestamp,
            unitLabel: unitLabel
        )
    }

    /// Averages runs of points down to `maximumSampleCount`; short drives keep every point.
    private static func bucketed(_ points: [LocationPoint], factor: Double) -> [Sample] {
        let bucketSize = max(1, Int((Double(points.count) / Double(maximumSampleCount)).rounded(.up)))

        return stride(from: 0, to: points.count, by: bucketSize).map { startIndex in
            let bucket = points[startIndex..<min(startIndex + bucketSize, points.count)]
            let averageKmh = bucket.reduce(0) { $0 + max(0, $1.speedKmh) } / Double(bucket.count)
            return Sample(time: bucket[bucket.startIndex].timestamp, speed: averageKmh * factor)
        }
    }
}
