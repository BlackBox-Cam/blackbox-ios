import Foundation
import Testing
@testable import BlackBox

struct SpeedChartDataTests {
    @Test func selectionKeepsTheOriginalGPSCheckpointWhenTheLineIsThinned() throws {
        let start = Date(timeIntervalSinceReferenceDate: 780_000_000)
        let points: [LocationPoint] = (0..<500).map { index in
            let offset = Double(index)
            let latitude = 5.5 + offset / 10_000
            let speed = Double(index % 90)
            return LocationPoint(
                sessionId: "drive", latitude: latitude,
                longitude: -0.2, altitudeMetres: 30, speedKmh: speed,
                accuracyMetres: 9, timestamp: start.addingTimeInterval(offset),
                isEstimated: index == 241
            )
        }
        let data = try #require(SpeedChartData.make(from: points, averageSpeedKmh: 30, usesMph: true, unitLabel: "mph"))
        let full = data.window(zoom: 1, center: start)
        let selectedIndex = try #require(data.nearestIndex(to: start.addingTimeInterval(241.2), in: full))

        #expect(data.samples[selectedIndex].point == points[241])
        #expect(data.samples[selectedIndex].speed == points[241].speedKmh * 0.621371)

        let plotted = data.plottedSamples(in: full, selectedIndex: selectedIndex)
        #expect(plotted.contains(data.samples[selectedIndex]))
        #expect(plotted.count < data.samples.count)

        let zoomed = data.window(zoom: 8, center: data.end)
        #expect(zoomed.upperBound == data.end)
        #expect(data.nearestIndex(to: start, in: zoomed).map { zoomed.contains(data.samples[$0].time) } == true)
    }

    @Test func estimatedPointsNameTheLastGoodFixTheyRepeat() throws {
        let start = Date(timeIntervalSinceReferenceDate: 780_000_000)
        let points: [LocationPoint] = (0..<5).map { index in
            LocationPoint(
                sessionId: "drive", latitude: 5.5, longitude: -0.2, altitudeMetres: nil,
                speedKmh: 40, accuracyMetres: 5, timestamp: start.addingTimeInterval(Double(index) * 60),
                isEstimated: index == 2 || index == 3
            )
        }
        let data = try #require(SpeedChartData.make(from: points, averageSpeedKmh: 40, usesMph: false, unitLabel: "km/h"))

        #expect(data.lastGoodFix(before: 3)?.point == points[1])
        #expect(data.lastGoodFix(before: 2)?.point == points[1])
        #expect(data.lastGoodFix(before: 0) == nil)
    }
}
