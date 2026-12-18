import MapKit
import SwiftUI

struct PlannedRoutePreview: View {
    let route: PlannedRoute

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s8) {
            LabeledContent("Planned distance", value: DisplayFormatting.distance(route.distanceMetres))
            Map(interactionModes: [.pan, .zoom]) {
                MapPolyline(coordinates: route.points.map {
                    CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude)
                })
                .stroke(Palette.accent, lineWidth: 4)
            }
            .frame(height: 200)
            .clipShape(.rect(cornerRadius: Radius.sm))
            .accessibilityLabel("Planned route preview")
        }
    }
}
