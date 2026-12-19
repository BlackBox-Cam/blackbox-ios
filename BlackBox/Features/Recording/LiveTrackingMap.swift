import MapKit
import SwiftUI

struct LiveTrackingMap: View {
    let fixes: [TripTraceFix]

    var body: some View {
        if let fix = fixes.last {
            Map(interactionModes: []) {
                ForEach(sections, id: \.first?.timestamp) { section in
                    if section.count > 1 {
                        MapPolyline(coordinates: section.map(coordinate))
                            .stroke(Palette.accent, lineWidth: 4)
                    }
                }
                Marker("Latest GPS point", coordinate: coordinate(fix))
                    .tint(Palette.accent)
            }
            .mapStyle(.standard(pointsOfInterest: .excludingAll))
            .accessibilityLabel("Recent recorded route")
        } else {
            ContentUnavailableView("Waiting for GPS", systemImage: Icon.route.systemName)
                .foregroundStyle(Palette.inkMuted)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Palette.surfaceRaised)
        }
    }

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
