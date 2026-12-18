import MapKit
import SwiftUI

/// Draws the local route geometry independently of any basemap tiles.
struct RecordedRouteDiagram: View {
    let route: RecordedRoute
    let plannedRoute: PlannedRoute?
    let selected: RecordedRoute.Fix?

    var body: some View {
        Canvas { context, size in
            if let plannedRoute {
                draw(plannedRoute.points.map {
                    CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude)
                }, in: context, size: size, color: Palette.inkMuted, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
            }
            for section in route.sections {
                draw(section.coordinates, in: context, size: size, color: Palette.accent, style: StrokeStyle(lineWidth: 3))
            }
            if let first = route.fixes.first {
                context.draw(Text("Start").font(.caption2), at: point(first.coordinate, size: size), anchor: .bottom)
            }
            if let last = route.fixes.last, last.id != route.fixes.first?.id {
                context.draw(Text("End").font(.caption2), at: point(last.coordinate, size: size), anchor: .top)
            }
            if let selected {
                let marker = point(selected.coordinate, size: size)
                context.fill(Path(ellipseIn: CGRect(x: marker.x - 4, y: marker.y - 4, width: 8, height: 8)), with: .color(Palette.accent))
            }
        }
        .background(Palette.surface, in: .rect(cornerRadius: Radius.sm))
        .clipShape(.rect(cornerRadius: Radius.sm))
        .accessibilityLabel("Recorded route without a basemap")
    }

    private func point(_ coordinate: CLLocationCoordinate2D, size: CGSize) -> CGPoint {
        let span = route.region.span
        let scale = min((size.width - 36) / span.longitudeDelta, (size.height - 36) / span.latitudeDelta)
        var longitude = coordinate.longitude - route.region.center.longitude
        if longitude > 180 { longitude -= 360 }
        if longitude < -180 { longitude += 360 }
        return CGPoint(
            x: size.width / 2 + longitude * scale,
            y: size.height / 2 - (coordinate.latitude - route.region.center.latitude) * scale
        )
    }

    private func draw(
        _ coordinates: [CLLocationCoordinate2D], in context: GraphicsContext, size: CGSize,
        color: Color, style: StrokeStyle
    ) {
        guard let first = coordinates.first else { return }
        var path = Path()
        path.move(to: point(first, size: size))
        for coordinate in coordinates.dropFirst() { path.addLine(to: point(coordinate, size: size)) }
        context.stroke(path, with: .color(color), style: style)
    }
}
