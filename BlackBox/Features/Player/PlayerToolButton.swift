import SwiftUI

/// An editing tool under the player (Trim, Merge, Share): a 56pt `surfaceRaised` tile
/// with its caption below.
struct PlayerToolButton: View {
    let title: String
    let icon: Icon
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: Spacing.s6) {
                Image(systemName: icon.systemName)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(Palette.ink)
                    .frame(width: Metrics.button, height: Metrics.button)
                    .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.lg))

                Text(title)
                    .textStyle(.label)
                    .foregroundStyle(Palette.ink)
            }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}
