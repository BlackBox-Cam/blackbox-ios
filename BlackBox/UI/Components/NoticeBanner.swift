import SwiftUI

/// The design system's Banner: a non-blocking warning or confirmation.
/// A title (2–4 words) and one line of detail, an icon disc and an optional Dismiss button.
/// If the user must decide something, use `AlertDialogCard` instead.
struct NoticeBanner: View {
    enum Surface {
        /// Over live footage: `hud` panel with `onHud` text.
        case overFootage
        /// On an ordinary screen: `surfaceRaised`.
        case solid
    }

    enum Tone {
        /// Warm phone, storage low: `warning` on `warningSoft`.
        case warning
        /// Overheating, storage critical: `record` on `recordSoft`.
        case critical
        /// Positive confirmations: `accent` on `accentSoft`.
        case positive
    }

    let icon: Icon
    let title: String
    let message: String
    var tone: Tone = .warning
    var surface: Surface = .solid
    var dismissLabel = "Dismiss"
    var onDismiss: (() -> Void)?

    var body: some View {
        HStack(spacing: Spacing.s12) {
            HStack(spacing: Spacing.s12) {
                Image(systemName: icon.systemName)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(iconForeground)
                    .frame(width: 36, height: 36)
                    .background(iconBackground, in: .circle)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .textStyle(.body, weight: .bold)
                        .foregroundStyle(primaryText)

                    Text(message)
                        .textStyle(.label, weight: .medium)
                        .foregroundStyle(secondaryText)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .combine)

            if let onDismiss {
                Button(dismissLabel, systemImage: Icon.close.systemName, action: onDismiss)
                    .buttonStyle(.icon)
                    .foregroundStyle(secondaryText)
                    .accessibilityLabel(dismissLabel)
            }
        }
        .padding(.leading, Spacing.s14)
        .padding(.trailing, onDismiss == nil ? Spacing.s14 : Spacing.s4)
        .padding(.vertical, onDismiss == nil ? Spacing.s12 : Spacing.s4)
        .frame(minHeight: 60)
        .background(surface == .overFootage ? Palette.hud : Palette.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
        .accessibilityAddTraits(.updatesFrequently)
    }

    private var primaryText: Color {
        surface == .overFootage ? Palette.onHud : Palette.ink
    }

    private var secondaryText: Color {
        surface == .overFootage ? Palette.onHudMuted : Palette.inkMuted
    }

    private var iconForeground: Color {
        switch tone {
        case .warning: Palette.warning
        case .critical: Palette.record
        case .positive: Palette.accent
        }
    }

    private var iconBackground: Color {
        switch tone {
        case .warning: Palette.warningSoft
        case .critical: Palette.recordSoft
        case .positive: Palette.accentSoft
        }
    }
}

#Preview {
    VStack {
        NoticeBanner(
            icon: .thermometer,
            title: "Phone is warm",
            message: "Recording at 720p until it cools down",
            surface: .overFootage,
            onDismiss: {}
        )
        NoticeBanner(icon: .storage, title: "Storage almost full", message: "420 MB left")
    }
    .padding()
    .background(Palette.cameraSky)
}
