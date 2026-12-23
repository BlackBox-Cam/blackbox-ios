import MapKit
import SwiftUI

/// Taps and drags along a recorded route on a `Map`. Everything is measured in screen
/// (`.global`) coordinates on both sides: the finger and `MapProxy`'s conversions. The maps pad
/// their safe area for the header and sheet, and a view's local space and the map's local
/// space don't line up under that padding.
///
/// A drag that starts on the route scrubs along it, and the map stops panning until the finger
/// lifts. A drag that starts anywhere else moves the map as usual. Any touch that lifts without
/// moving is passed on as a tap, wherever it lands.
struct RouteScrubGesture: ViewModifier {
    /// Whether a screen point is on the route. Checked once, where the finger first lands.
    let startsOnRoute: (CGPoint) -> Bool
    let onScrub: (CGPoint) -> Void
    let onTap: (CGPoint) -> Void
    @Binding var isScrubbing: Bool

    @State private var touch: Touch = .none

    private enum Touch {
        case none, onRoute, offRoute
    }

    func body(content: Content) -> some View {
        content.simultaneousGesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .global)
                .onChanged { value in
                    if touch == .none {
                        touch = startsOnRoute(value.startLocation) ? .onRoute : .offRoute
                        if touch == .onRoute { isScrubbing = true }
                    }
                    if touch == .onRoute, Self.moved(value) {
                        onScrub(value.location)
                    }
                }
                .onEnded { value in
                    if !Self.moved(value) { onTap(value.location) }
                    touch = .none
                    isScrubbing = false
                }
        )
    }

    private static func moved(_ value: DragGesture.Value) -> Bool {
        hypot(value.translation.width, value.translation.height) > 6
    }
}

extension View {
    /// See `RouteScrubGesture`. Pass `isScrubbing` on to the map as
    /// `interactionModes: isScrubbing ? [] : [.pan, .zoom]`.
    func routeScrubbing(
        isScrubbing: Binding<Bool>,
        startsOnRoute: @escaping (CGPoint) -> Bool,
        onScrub: @escaping (CGPoint) -> Void,
        onTap: @escaping (CGPoint) -> Void
    ) -> some View {
        modifier(RouteScrubGesture(startsOnRoute: startsOnRoute, onScrub: onScrub, onTap: onTap, isScrubbing: isScrubbing))
    }
}

extension MapProxy {
    /// How many metres on the ground `points` screen points cover at a screen point, so a
    /// finger's reach becomes a search distance at any zoom.
    func metres(across points: CGFloat, at point: CGPoint) -> Double? {
        guard let a = convert(point, from: .global),
              let b = convert(CGPoint(x: point.x + points, y: point.y), from: .global) else { return nil }
        return CLLocation(latitude: a.latitude, longitude: a.longitude)
            .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
    }

    /// The time on `route` nearest a screen point, within `reach` screen points.
    func routeTime(on route: RecordedRoute, at point: CGPoint, reach: CGFloat, preferredTime: Date?) -> Date? {
        guard let coordinate = convert(point, from: .global),
              let metres = metres(across: reach, at: point) else { return nil }
        return route.playbackAnchor(near: coordinate, preferredTime: preferredTime, within: metres)
    }
}
