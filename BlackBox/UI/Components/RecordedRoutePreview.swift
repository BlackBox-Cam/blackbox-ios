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
                .stroke(Palette.part2, style: StrokeStyle(lineWidth: 3, dash: [7, 5]))
            }

            ForEach(route.sections) { section in
                if section.coordinates.count > 1 {
                    MapPolyline(coordinates: section.coordinates)
                        .stroke(Palette.accent, lineWidth: 4)
                }
            }

            if let first = route.fixes.first {
                Marker("Start", coordinate: first.coordinate).tint(Palette.accent)
            }
            if let last = route.fixes.last, last.id != route.fixes.first?.id {
                Marker("End", coordinate: last.coordinate).tint(Palette.accent)
            }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .accessibilityLabel("Recorded route preview")
    }
}
