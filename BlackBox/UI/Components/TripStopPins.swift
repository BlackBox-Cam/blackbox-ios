import MapKit
import SwiftUI

/// A trip's stop on a map: its number in the trip, its place and whether it was reached,
/// skipped or is still ahead. Planned and added stops are drawn the same way.
struct TripStopPin: Identifiable, Equatable {
    let id: UUID
    let number: Int
    let name: String
    let latitude: Double
    let longitude: Double
    let state: ItineraryMarker.StopState

    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }

    static func pins(stops: [PlannedTrip.Stop], visit: (PlannedTrip.Stop) -> TripStopVisit?) -> [TripStopPin] {
        stops.enumerated().map { index, stop in
            let state: ItineraryMarker.StopState = switch visit(stop) {
            case .none: .planned
            case .some(let visit) where visit.isSkipped: .skipped
            case .some: .reached
            }
            return TripStopPin(
                id: stop.id, number: index + 1, name: stop.endpoint.name,
                latitude: stop.endpoint.latitude, longitude: stop.endpoint.longitude, state: state
            )
        }
    }
}

/// The numbered stop markers, as the Stops list draws them.
struct TripStopAnnotations: MapContent {
    let pins: [TripStopPin]
    var size: CGFloat = 26

    var body: some MapContent {
        ForEach(pins) { pin in
            Annotation("Stop \(pin.number), \(pin.name)", coordinate: pin.coordinate) {
                ItineraryMarker(kind: .stop(pin.number, pin.state), size: size)
                    .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
            }
            .annotationTitles(.hidden)
        }
    }
}
