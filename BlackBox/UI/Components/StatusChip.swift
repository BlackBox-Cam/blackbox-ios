import SwiftUI

/// A chip states a condition in 1–3 words. Never tappable.
struct StatusChip: View {
    enum Tone {
        /// The current setup (1080p · 30 fps, Rear camera): `inkMuted` on `surfaceControl`.
        case neutral
        /// Ready states (GPS ready): `accent` on `accentSoft`.
        case positive
        /// Caution (Phone warm): `warning` on `warningSoft`.
        case warning
    }

    let text: String
    var tone: Tone = .neutral
    /// Shows a leading status dot for a live state.
    var showsDot = false

    var body: some View {
        HStack(spacing: Spacing.s6) {
            if showsDot {
                Circle()
                    .fill(foreground)
                    .frame(width: 7, height: 7)
                    .accessibilityHidden(true)
            }

            Text(text)
        }
        .textStyle(.label)
        .foregroundStyle(foreground)
        .padding(.horizontal, tone == .neutral ? Spacing.s10 : 11)
        .padding(.vertical, tone == .neutral ? Spacing.s6 : 7)
        .background(background, in: .capsule)
    }

    private var foreground: Color {
        switch tone {
        case .neutral: Palette.inkMuted
        case .positive: Palette.accent
        case .warning: Palette.warning
        }
    }

    private var background: Color {
        switch tone {
        case .neutral: Palette.surfaceControl
        case .positive: Palette.accentSoft
        case .warning: Palette.warningSoft
        }
    }
}

#Preview {
    VStack {
        StatusChip(text: "1080p · 30 fps")
        StatusChip(text: "GPS ready", tone: .positive, showsDot: true)
        StatusChip(text: "Phone warm", tone: .warning)
    }
    .padding()
    .background(Palette.surface)
}
