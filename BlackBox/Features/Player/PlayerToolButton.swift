import SwiftUI

/// An editing tool under the player (Trim, Merge, Share, Delete): a 56pt tile with its
/// caption below.
struct PlayerToolButton: View {
    enum Tone {
        /// `ink` on `surfaceRaised`.
        case standard
        /// The main action of the row: `onAccent` on `accent`.
        case accent
        /// Delete: `record` on `recordSoft`, caption in `record`.
        case destructive
    }

    let title: String
    let icon: Icon
    var tone: Tone = .standard
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: Spacing.s6) {
                Image(systemName: icon.systemName)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(glyphColor)
                    .frame(width: Metrics.button, height: Metrics.button)
                    .background(tileColor, in: .rect(cornerRadius: Radius.lg))

                Text(title)
                    .textStyle(.label, weight: .semibold)
                    .foregroundStyle(tone == .destructive ? Palette.record : Palette.ink)
            }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private var glyphColor: Color {
        switch tone {
        case .standard: Palette.ink
        case .accent: Palette.onAccent
        case .destructive: Palette.record
        }
    }

    private var tileColor: Color {
        switch tone {
        case .standard: Palette.surfaceRaised
        case .accent: Palette.accent
        case .destructive: Palette.recordSoft
        }
    }
}
