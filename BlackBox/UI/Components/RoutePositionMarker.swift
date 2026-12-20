import SwiftUI

/// Where you are now on a live map: an `accent` dot with a soft halo.
struct RoutePositionMarker: View {
    var body: some View {
        ZStack {
            Circle()
                .fill(Palette.accent.opacity(0.2))
                .frame(width: 32, height: 32)
            Circle()
                .fill(Palette.accent)
                .overlay { Circle().strokeBorder(Palette.surfaceRaised, lineWidth: 3) }
                .frame(width: 16, height: 16)
        }
        .accessibilityHidden(true)
    }
}
