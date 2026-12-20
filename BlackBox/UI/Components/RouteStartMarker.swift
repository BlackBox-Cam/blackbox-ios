import SwiftUI

/// A route's start on a map: an `accent` dot with a light casing and a dark centre.
struct RouteStartMarker: View {
    /// Planned endpoints are drawn hollow, before anything has been recorded.
    var isPlanned = false

    var body: some View {
        Circle()
            .fill(isPlanned ? Palette.surfaceRaised : Palette.accent)
            .overlay {
                Circle().strokeBorder(isPlanned ? Palette.accent : Palette.surfaceRaised, lineWidth: isPlanned ? 4 : 3)
            }
            .overlay {
                if !isPlanned {
                    Circle().fill(Palette.surfaceRaised).frame(width: 6, height: 6)
                }
            }
            .frame(width: 18, height: 18)
            .accessibilityHidden(true)
    }
}
