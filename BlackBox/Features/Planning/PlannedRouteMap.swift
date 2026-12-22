import MapKit
import SwiftUI

/// The planner's map: the suggested route dashed in the plan colour between hollow start and end
/// markers. Without a route preview it shows the two endpoints only.
struct PlannedRouteMap: View {
    let start: PlannedTrip.Endpoint
    let end: PlannedTrip.Endpoint
    let route: PlannedRoute?
    var stops: [PlannedTrip.Stop] = []

    var body: some View {
        Map(initialPosition: .automatic, interactionModes: [.pan, .zoom]) {
            if let route, route.points.count > 1 {
                MapPolyline(coordinates: route.points.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) })
                    .stroke(Palette.part2, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round, dash: [2, 8]))
            }
            Annotation("Start, \(start.name)", coordinate: coordinate(start)) {
                RouteStartMarker(isPlanned: true)
            }
            ForEach(Array(stops.enumerated()), id: \.element.id) { index, stop in
                Marker("Stop \(index + 1), \(stop.endpoint.name)", coordinate: coordinate(stop.endpoint))
            }
            Annotation("End, \(end.name)", coordinate: coordinate(end)) {
                RouteEndMarker(isPlanned: true)
            }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .mapControlVisibility(.hidden)
        .accessibilityLabel(route == nil
            ? "Map showing the selected start and end points"
            : "Map of the suggested route from \(start.name) to \(end.name)")
        .id(MapIdentity(start: start, end: end, stops: stops, hasRoute: route != nil))
    }

    private func coordinate(_ endpoint: PlannedTrip.Endpoint) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: endpoint.latitude, longitude: endpoint.longitude)
    }
}

/// Rebuilds the map, and so reframes it, when the endpoints or the route change.
private struct MapIdentity: Hashable {
    let start: PlannedTrip.Endpoint
    let end: PlannedTrip.Endpoint
    let stops: [PlannedTrip.Stop]
    let hasRoute: Bool
}
