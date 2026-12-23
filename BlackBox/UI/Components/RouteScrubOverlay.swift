import MapKit
import SwiftUI

/// Lets a touch that starts on a route tap or drag along it, while a drag that starts anywhere
/// else still moves the map. It sits over a `Map` inside the same `MapReader`. Its hit area is
/// the route drawn wide in screen space, redrawn whenever the camera moves.
struct RouteScrubOverlay: View {
    let proxy: MapProxy
    let lines: [[CLLocationCoordinate2D]]
    /// Bumped by the map's camera changes, so the hit area follows the route.
    let cameraRevision: Int
    var hitWidth: CGFloat = 56
    /// A finger moving along the route, in the map's coordinate space.
    let onScrub: (CGPoint) -> Void
    /// A touch on the route that lifted without moving.
    let onTap: (CGPoint) -> Void

    @State private var isScrubbing = false

    var body: some View {
        // The map's coordinate space covers the whole screen, so the hit area must too; inside
        // the safe area it would sit lower than the route it is drawn from.
        Color.clear
            .ignoresSafeArea()
            .contentShape(hitArea)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if isScrubbing || hypot(value.translation.width, value.translation.height) > 6 {
                            isScrubbing = true
                            onScrub(value.location)
                        }
                    }
                    .onEnded { value in
                        if !isScrubbing { onTap(value.location) }
                        isScrubbing = false
                    }
            )
            .accessibilityHidden(true)
    }

    private var hitArea: Path {
        _ = cameraRevision
        var path = Path()
        for line in lines {
            let points = line.compactMap { proxy.convert($0, to: .local) }
            guard let first = points.first else { continue }
            if points.count == 1 {
                path.addEllipse(in: CGRect(x: first.x - 1, y: first.y - 1, width: 2, height: 2))
            } else {
                path.addLines(points)
            }
        }
        return path.strokedPath(StrokeStyle(lineWidth: hitWidth, lineCap: .round, lineJoin: .round))
    }
}

extension MapProxy {
    /// How many metres on the ground `points` screen points cover at `point`, so a finger's
    /// reach can be turned into a search distance at any zoom.
    func metres(across points: CGFloat, at point: CGPoint) -> Double? {
        guard let a = convert(point, from: .local),
              let b = convert(CGPoint(x: point.x + points, y: point.y), from: .local) else { return nil }
        return CLLocation(latitude: a.latitude, longitude: a.longitude)
            .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
    }
}
