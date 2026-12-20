import MapKit
import SwiftUI

struct RecordedRoutePreview: View {
    let route: RecordedRoute
    let plannedRoute: PlannedRoute?

    var body: some View {
        Map(interactionModes: []) {
            if let plannedRoute {
                MapPolyline(coordinates: plannedRoute.points.map {
                    CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude)
                })
                .stroke(Palette.part2, style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: [2, 8]))
            }

            ForEach(route.sections) { section in
                if section.coordinates.count > 1 {
                    MapPolyline(coordinates: section.coordinates)
                        .stroke(Palette.surfaceRaised, style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round))
                    MapPolyline(coordinates: section.coordinates)
                        .stroke(Palette.accent, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                }
            }

            if let first = route.fixes.first {
                Annotation("Start", coordinate: first.coordinate) { RouteStartMarker() }
            }
            if let last = route.fixes.last, last.id != route.fixes.first?.id {
                Annotation("End", coordinate: last.coordinate) { RouteEndMarker() }
            }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .mapControlVisibility(.hidden)
        .accessibilityLabel("Recorded route preview")
    }
}
