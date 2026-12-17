import SwiftUI

/// One side handle of the trim frame: an `accent` bar with an `onAccent` grip line.
/// The hit area is widened to the 44pt minimum.
struct TrimHandle: View {
    let edge: HorizontalEdge
    let width: CGFloat

    var body: some View {
        UnevenRoundedRectangle(
            topLeadingRadius: edge == .leading ? Radius.sm : 0,
            bottomLeadingRadius: edge == .leading ? Radius.sm : 0,
            bottomTrailingRadius: edge == .trailing ? Radius.sm : 0,
            topTrailingRadius: edge == .trailing ? Radius.sm : 0
        )
        .fill(Palette.accent)
        .frame(width: width)
        .overlay {
            Capsule()
                .fill(Palette.onAccent)
                .frame(width: 2, height: 16)
        }
        .frame(width: width)
        // Widen the touch area to the 44pt minimum without changing the drawn width.
        .contentShape(Rectangle().inset(by: -(Metrics.touch - width) / 2))
    }
}
