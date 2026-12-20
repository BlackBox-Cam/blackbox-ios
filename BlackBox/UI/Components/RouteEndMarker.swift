import SwiftUI

/// A route's destination on a map: a dark rounded square with a light casing.
struct RouteEndMarker: View {
    /// Planned endpoints are drawn hollow, before anything has been recorded.
    var isPlanned = false

    var body: some View {
        RoundedRectangle(cornerRadius: 5)
            .fill(isPlanned ? Palette.surfaceRaised : Palette.ink)
            .overlay {
                RoundedRectangle(cornerRadius: 5)
                    .strokeBorder(isPlanned ? Palette.ink : Palette.surfaceRaised, lineWidth: isPlanned ? 4 : 3)
            }
            .overlay {
                if !isPlanned {
                    RoundedRectangle(cornerRadius: 1).fill(Palette.surfaceRaised).frame(width: 6, height: 6)
                }
            }
            .frame(width: 18, height: 18)
            .accessibilityHidden(true)
    }
}
