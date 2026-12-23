import MapKit
import SwiftUI

/// The trip-only screen's map: the route so far in `accent`, the planned route dashed and dimmed
/// behind it, the start and destination, and where you are now. It follows your position.
struct LiveTrackingMap: View {
    let fixes: [TripTraceFix]
    var plan: PlannedTrip? = nil
    /// The trip's stops, planned and added, numbered in the trip's order.
    var stops: [TripStopPin] = []

    @State private var position: MapCameraPosition = .automatic

    /// How far above the ground the camera sits while following you, in metres.
    private static let followDistance: CLLocationDistance = 1_800

    var body: some View {
        Map(position: $position, interactionModes: [.pan, .zoom]) {
            if let route = plan?.route, route.points.count > 1 {
                MapPolyline(coordinates: route.points.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) })
                    .stroke(Palette.part2.opacity(0.55), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round, dash: [2, 8]))
            }

            ForEach(sections, id: \.first?.timestamp) { section in
                if section.count > 1 {
                    MapPolyline(coordinates: section.map(coordinate))
                        .stroke(Palette.surfaceRaised, style: StrokeStyle(lineWidth: 9, lineCap: .round, lineJoin: .round))
                    MapPolyline(coordinates: section.map(coordinate))
                        .stroke(Palette.accent, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                }
            }

            if let first = fixes.first {
                Annotation("Trip start", coordinate: coordinate(first)) {
                    RouteStartMarker()
                }
            }

            if let end = plan?.end {
                Annotation("Destination, \(end.name)", coordinate: CLLocationCoordinate2D(latitude: end.latitude, longitude: end.longitude)) {
                    RouteEndMarker()
                        .opacity(0.5)
                }
            }

            TripStopAnnotations(pins: stops)

            if let last = fixes.last {
                Annotation("You are here", coordinate: coordinate(last)) {
                    RoutePositionMarker()
                }
            }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .mapControlVisibility(.hidden)
        .accessibilityLabel("Map of the trip so far, with your current position")
        .onChange(of: fixes.last?.timestamp) { _, _ in
            follow()
        }
        .onAppear(perform: follow)
    }

    private func follow() {
        guard let last = fixes.last else { return }
        withAnimation(.easeInOut(duration: 0.6)) {
            position = .camera(MapCamera(centerCoordinate: coordinate(last), distance: Self.followDistance))
        }
    }

    /// The trace split at pauses and GPS gaps, so a gap is never drawn as a straight line.
    private var sections: [[TripTraceFix]] {
        var result: [[TripTraceFix]] = []
        for fix in fixes {
            if result.isEmpty || fix.precedingBoundary != nil {
                result.append([fix])
            } else {
                result[result.count - 1].append(fix)
            }
        }
        return result
    }

    private func coordinate(_ fix: TripTraceFix) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: fix.latitude, longitude: fix.longitude)
    }
}
