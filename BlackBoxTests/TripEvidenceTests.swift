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
        #expect(hud.locationLines(at: date.addingTimeInterval(-1)).coordinates == "GPS unavailable")
        #expect(hud.locationLines(at: date).place == "Place unavailable")
        #expect(hud.locationLines(at: date.addingTimeInterval(3)).place == "Accra")
        #expect(hud.locationLines(at: date.addingTimeInterval(4)).coordinates == "Second")
        #expect(hud.locationLines(at: date.addingTimeInterval(4)).place == "Place unavailable")
        #expect(hud.locationLines(at: date.addingTimeInterval(15)).coordinates == "GPS unavailable")
    }

    private func fix(_ seconds: TimeInterval, latitude: Double, boundary: TripTraceFix.Boundary? = nil) -> TripTraceFix {
        TripTraceFix(
            timestamp: date.addingTimeInterval(seconds), latitude: latitude, longitude: -0.2,
            accuracyMetres: 5, speedMetresPerSecond: 10, precedingBoundary: boundary
        )
    }
}
