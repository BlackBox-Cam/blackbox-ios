import Foundation

/// Saved checkpoints and their speeds in the driver's configured unit.
nonisolated struct SpeedChartData: Equatable, Sendable {
    struct Sample: Identifiable, Equatable, Sendable {
        let point: LocationPoint
        let speed: Double

        var id: String { point.id }
        var time: Date { point.timestamp }
    }

    static let maximumSampleCount = 240

    let samples: [Sample]
    let peak: Sample
    let averageSpeed: Double
    let unitLabel: String

    var start: Date { samples[0].time }
    var end: Date { samples[samples.count - 1].time }
    var duration: TimeInterval { max(end.timeIntervalSince(start), 1) }

    static func make(
        from points: [LocationPoint],
        averageSpeedKmh: Double,
        usesMph: Bool,
        unitLabel: String
    ) -> SpeedChartData? {
        let factor = usesMph ? 0.621371 : 1
        let samples = points.sorted { $0.timestamp < $1.timestamp }.map {
            Sample(point: $0, speed: max(0, $0.speedKmh) * factor)
        }
        guard samples.count >= 2, let peak = samples.max(by: { $0.speed < $1.speed }) else { return nil }

        return SpeedChartData(samples: samples, peak: peak, averageSpeed: averageSpeedKmh * factor, unitLabel: unitLabel)
    }

    func window(zoom: Double, center: Date) -> ClosedRange<Date> {
        let length = duration / max(1, zoom)
        let offset = min(max(0, center.timeIntervalSince(start) - length / 2), duration - length)
        let lower = start.addingTimeInterval(offset)
        return lower...lower.addingTimeInterval(length)
    }

    func nearestIndex(to date: Date, in domain: ClosedRange<Date>) -> Int? {
        let first = lowerBound(domain.lowerBound)
        let end = lowerBound(domain.upperBound, afterMatches: true)
        guard first < end else { return nil }
        let right = min(max(first, lowerBound(date)), end - 1)
        guard right > first else { return right }
        let left = right - 1
        return abs(samples[left].time.timeIntervalSince(date)) <= abs(samples[right].time.timeIntervalSince(date))
            ? left : right
    }

    /// Keep original readings when thinning the line, and retain the selected point at any zoom.
    func plottedSamples(in domain: ClosedRange<Date>, selectedIndex: Int?) -> [Sample] {
        let first = max(0, lowerBound(domain.lowerBound) - 1)
        let end = min(samples.count, lowerBound(domain.upperBound, afterMatches: true) + 1)
        let strideLength = max(1, (end - first + Self.maximumSampleCount - 1) / Self.maximumSampleCount)
        var indices = Set(stride(from: first, to: end, by: strideLength))
        indices.insert(end - 1)
        if let peakIndex = nearestIndex(to: peak.time, in: peak.time...peak.time), domain.contains(peak.time) {
            indices.insert(peakIndex)
        }
        if let selectedIndex, (first..<end).contains(selectedIndex) { indices.insert(selectedIndex) }
        return indices.sorted().map { samples[$0] }
    }

    /// The last good fix an estimated point repeats, or `nil` if there is none before it.
    func lastGoodFix(before index: Int) -> Sample? {
        samples[..<min(max(0, index), samples.count)].last { !$0.point.isEstimated }
    }

    private func lowerBound(_ date: Date, afterMatches: Bool = false) -> Int {
        var lower = 0
        var upper = samples.count
        while lower < upper {
            let middle = lower + (upper - lower) / 2
            let time = samples[middle].time
            if time < date || (afterMatches && time == date) {
                lower = middle + 1
            } else {
                upper = middle
            }
        }
        return lower
    }
}
