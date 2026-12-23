import MapKit
import SwiftUI

struct RecordedRoutePreview: View {
    let route: RecordedRoute
    let plannedRoute: PlannedRoute?
    /// Trip Only captures to pin on the route; the chosen one is drawn larger.
    var captures: [TripAttachment] = []
    var selectedCaptureID: UUID?
    var stops: [TripStopPin] = []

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

            TripStopAnnotations(pins: stops, size: 22)

            ForEach(captures.filter { $0.state == .saved && $0.placement != nil }) { capture in
                if let placement = capture.placement {
                    Annotation(
                        capture.kind.title,
                        coordinate: CLLocationCoordinate2D(latitude: placement.latitude, longitude: placement.longitude)
                    ) {
                        TripCapturePin(kind: capture.kind, isSelected: capture.id == selectedCaptureID)
                    }
                    .annotationTitles(.hidden)
                }
            }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .mapControlVisibility(.hidden)
        .accessibilityLabel("Recorded route preview")
    }
}
