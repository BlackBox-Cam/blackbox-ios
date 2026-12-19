import CoreImage
import Foundation
import Testing
@testable import BlackBox

struct TripEvidenceTests {
    private let date = Date(timeIntervalSinceReferenceDate: 780_000_000)

    @Test func distanceUsesOnlyMeasuredSections() {
        var distance = TripDistanceAccumulator()
        distance.append(fix(0, latitude: 5.6))
        #expect(distance.result(isIncomplete: false) == .unavailable)
        distance.append(fix(4, latitude: 5.6004))
        distance.append(fix(22, latitude: 5.61, boundary: .pause))
        distance.append(fix(26, latitude: 5.6104))
        let afterPause = distance.result(isIncomplete: false)
        #expect(afterPause.coverage == .available)
        #expect((87...91).contains(afterPause.metres))
        distance.append(fix(90, latitude: 5.64, boundary: .gpsGap))
        let afterOutage = distance.result(isIncomplete: false)
        #expect(afterOutage.coverage == .partial)
        #expect(afterOutage.metres == afterPause.metres)
    }

    @Test func arrivalDwellRestartsAfterAnOutageOrPassBy() {
        let clock = ContinuousClock.now
        var dwell = PlannedTripDwell()
        func sample(at seconds: Int, speed: Double = 1, accuracy: Double = 10) -> Bool {
            let time = date.addingTimeInterval(Double(seconds))
            return dwell.accepts(
                distance: 35, accuracy: accuracy, speed: speed, fixTime: time,
                now: time, clock: clock.advanced(by: .seconds(seconds)), arrival: true
            )
        }

        #expect(!sample(at: 0))
        #expect(!sample(at: 4))
        #expect(!sample(at: 8, speed: 12))
        #expect(!sample(at: 9))
        #expect(!sample(at: 13, accuracy: 60))
        #expect(!sample(at: 17))
        #expect(!sample(at: 21))
        #expect(sample(at: 25))
    }

    @Test func overlayNeverUsesAFutureOrExpiredFix() {
        var hud = VideoHUDSnapshot()
        hud.record(.init(timestamp: date, coordinates: "First", place: "Accra", placeResolvedAt: date.addingTimeInterval(2)))
        hud.record(.init(timestamp: date.addingTimeInterval(4), coordinates: "Second"))
        #expect(hud.location(at: date.addingTimeInterval(-1)) == .unavailable(lastFixSecondsAgo: nil))
        #expect(hud.location(at: date) == .unnamed(coordinates: "First"))
        #expect(hud.location(at: date.addingTimeInterval(3)) == .known(place: "Accra", coordinates: "First"))
        #expect(hud.location(at: date.addingTimeInterval(4)) == .unnamed(coordinates: "Second"))
        #expect(hud.location(at: date.addingTimeInterval(14)) == .unnamed(coordinates: "Second"))
        #expect(hud.location(at: date.addingTimeInterval(15)) == .unavailable(lastFixSecondsAgo: 11))
    }

    @Test(arguments: [[1920, 1080], [1080, 1920], [1280, 720]])
    func videoOverlayAnchorsThePlatesToTheBottomCorners(dimensions: [Int]) throws {
        let renderer = HUDOverlayRenderer()
        let width = dimensions[0]
        let height = dimensions[1]
        let inset = (16 * max(2.0 / 3.0, Double(min(width, height)) / 1080)).rounded(.up)
        var hud = VideoHUDSnapshot(showsLocation: false, speed: "52 km/h")
        hud.record(.init(timestamp: date, coordinates: "5.5613° N, 0.1792° W", place: "Ring Road East, Osu", placeResolvedAt: date))

        #expect(hud.location(at: date) == nil)
        let telemetry = try #require(renderer.overlayImageIfNeeded(
            timestamp: "16 DEC 2026 08:36:51", speed: hud.speed, location: hud.location(at: date),
            canvasWidth: width, canvasHeight: height
        ))
        #expect(abs(Double(telemetry.extent.minX) - inset) < 0.5)
        #expect(abs(Double(telemetry.extent.minY) - inset) < 0.5)
        #expect(telemetry.extent.maxX < Double(width) / 2)

        hud.showsLocation = true
        let bothPlates = try #require(renderer.overlayImageIfNeeded(
            timestamp: "16 DEC 2026 08:36:51", speed: hud.speed, location: hud.location(at: date),
            canvasWidth: width, canvasHeight: height
        ))
        #expect(abs(Double(bothPlates.extent.minX) - inset) < 0.5)
        #expect(abs(Double(bothPlates.extent.minY) - inset) < 0.5)
        #expect(abs(Double(bothPlates.extent.maxX) - (Double(width) - inset)) < 0.5)
        #expect(bothPlates.extent.maxY == telemetry.extent.maxY)
    }

    private func fix(_ seconds: TimeInterval, latitude: Double, boundary: TripTraceFix.Boundary? = nil) -> TripTraceFix {
        TripTraceFix(
            timestamp: date.addingTimeInterval(seconds), latitude: latitude, longitude: -0.2,
            accuracyMetres: 5, speedMetresPerSecond: 10, precedingBoundary: boundary
        )
    }
}
