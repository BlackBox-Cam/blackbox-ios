import MapKit
import SwiftUI

/// A small, non-interactive picture of a route for cards and list rows (Home's last drive,
/// History's trips). Drawn without map tiles so lists stay light; the planned route, if any,
/// is dashed behind it. Without a route it shows a muted route icon.
struct RouteThumbnail: View {
    let route: RecordedRoute?
    var plannedRoute: PlannedRoute? = nil
    var cornerRadius: CGFloat = Radius.sm

    var body: some View {
        ZStack {
            Palette.surfaceControl

            if let route, !route.fixes.isEmpty {
                Canvas { context, size in
                    let frame = ThumbnailFrame(route: route, plannedRoute: plannedRoute, size: size)
                    if let plannedRoute {
                        let path = frame.path(plannedRoute.points.map {
                            CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude)
                        })
                        context.stroke(path, with: .color(Palette.part2), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [1.5, 4]))
                    }
                    for section in route.sections where section.coordinates.count > 1 {
                        let path = frame.path(section.coordinates)
                        context.stroke(path, with: .color(Palette.surfaceRaised), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                        context.stroke(path, with: .color(Palette.accent), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    }
                    if let first = route.fixes.first {
                        let point = frame.point(first.coordinate)
                        context.fill(Path(ellipseIn: CGRect(x: point.x - 3.5, y: point.y - 3.5, width: 7, height: 7)), with: .color(Palette.accent))
                    }
                }
            } else {
                Image(systemName: Icon.route.systemName)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Palette.inkMuted)
            }
        }
        .clipShape(.rect(cornerRadius: cornerRadius))
        .accessibilityHidden(true)
    }
}

/// Fits coordinates into the thumbnail with an 8pt inset, keeping the route's proportions.
private struct ThumbnailFrame {
    let minLatitude: Double
    let minLongitude: Double
    let scale: Double
    let offset: CGPoint
    let height: CGFloat

    init(route: RecordedRoute, plannedRoute: PlannedRoute?, size: CGSize) {
        var latitudes = route.fixes.map(\.latitude)
        var longitudes = route.fixes.map(\.longitude)
        if let plannedRoute {
            latitudes += plannedRoute.points.map(\.latitude)
            longitudes += plannedRoute.points.map(\.longitude)
        }
        let minLatitude = latitudes.min() ?? 0
        let minLongitude = longitudes.min() ?? 0
        let latitudeSpan = max((latitudes.max() ?? 0) - minLatitude, 0.0005)
        let longitudeSpan = max((longitudes.max() ?? 0) - minLongitude, 0.0005)
        let inset: CGFloat = 8
        let width = max(size.width - inset * 2, 1)
        let height = max(size.height - inset * 2, 1)
        let scale = min(width / longitudeSpan, height / latitudeSpan)
        self.minLatitude = minLatitude
        self.minLongitude = minLongitude
        self.scale = scale
        self.offset = CGPoint(
            x: inset + (width - longitudeSpan * scale) / 2,
            y: inset + (height - latitudeSpan * scale) / 2
        )
        self.height = size.height
    }

    func point(_ coordinate: CLLocationCoordinate2D) -> CGPoint {
        CGPoint(
            x: offset.x + (coordinate.longitude - minLongitude) * scale,
            y: height - offset.y - (coordinate.latitude - minLatitude) * scale
        )
    }

    func path(_ coordinates: [CLLocationCoordinate2D]) -> Path {
        var path = Path()
        guard let first = coordinates.first else { return path }
        path.move(to: point(first))
        for coordinate in coordinates.dropFirst() { path.addLine(to: point(coordinate)) }
        return path
    }
}
