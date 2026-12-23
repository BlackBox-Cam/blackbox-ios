import Foundation
import Testing
@testable import BlackBox

@MainActor
struct PlannedTripDepartureTests {
    private let start = Date(timeIntervalSinceReferenceDate: 780_000_000)

    private func at(_ second: Double) -> Date { start.addingTimeInterval(second) }

    @Test func startsOnlyAfterBeingAtTheStartAndDrivingOff() {
        var departure = PlannedTripDeparture()
        // Far from the start without having been there: never starts.
        #expect(!departure.accepts(distance: 900, accuracy: 5, fixTime: at(0), now: at(0)))
        #expect(!departure.accepts(distance: 900, accuracy: 5, fixTime: at(3), now: at(3)))

        #expect(!departure.accepts(distance: 20, accuracy: 10, fixTime: at(10), now: at(10)))
        #expect(departure.hasBeenInside)
        // The first clear fix outside isn't enough on its own; the second, two seconds on, is.
        #expect(!departure.accepts(distance: 200, accuracy: 5, fixTime: at(20), now: at(20)))
        #expect(!departure.accepts(distance: 210, accuracy: 5, fixTime: at(21), now: at(21)))
        #expect(departure.accepts(distance: 230, accuracy: 5, fixTime: at(22), now: at(22)))
    }

    @Test func ignoresWeakStaleAndBorderlineFixes() {
        var departure = PlannedTripDeparture()
        departure.noteInside()
        // Weak accuracy, a stale fix, and a fix that could still be inside the area.
        #expect(!departure.accepts(distance: 400, accuracy: 80, fixTime: at(0), now: at(0)))
        #expect(!departure.accepts(distance: 400, accuracy: 5, fixTime: at(0), now: at(30)))
        #expect(!departure.accepts(distance: 160, accuracy: 20, fixTime: at(1), now: at(1)))
        // Coming back inside starts the count again.
        #expect(!departure.accepts(distance: 300, accuracy: 5, fixTime: at(2), now: at(2)))
        #expect(!departure.accepts(distance: 50, accuracy: 5, fixTime: at(3), now: at(3)))
        #expect(!departure.accepts(distance: 300, accuracy: 5, fixTime: at(4), now: at(4)))
        #expect(departure.accepts(distance: 320, accuracy: 5, fixTime: at(6), now: at(6)))
    }

    @Test func scheduledTimesDropTheirSeconds() {
        let chosen = Date(timeIntervalSinceReferenceDate: 780_000_052)
        #expect(TripScheduleTimeView.wholeMinute(chosen).timeIntervalSinceReferenceDate == 780_000_000)
        let exact = Date(timeIntervalSinceReferenceDate: 780_000_060)
        #expect(TripScheduleTimeView.wholeMinute(exact) == exact)
    }
}
