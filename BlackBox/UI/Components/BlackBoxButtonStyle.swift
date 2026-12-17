import SwiftUI

/// The design system's Button. One `primary` per screen; everything else is secondary.
///
/// Usage: `Button("Play video", systemImage: Icon.play.systemName, action: play)
///     .buttonStyle(.blackBox(.primary))`
struct BlackBoxButtonStyle: ButtonStyle {
    enum Variant {
        /// The single main action: `accent` fill, `onAccent` text, 56pt tall.
        case primary
        /// Neutral alternatives (Share, Keep recording, Save to Files) on `surfaceControl`.
        case secondary
        /// A delete that still needs confirming: `record` text on `recordSoft`.
        case destructive
        /// The one irreversible choice in a dialog, such as "End and save drive".
        case destructiveFill
        /// Cancel and Reset in navigation bars: muted text, no fill.
        case ghost
        /// Small header action (Select, Done) on `surfaceControl`.
        case pill
        /// Small header action that is the screen's primary (Merge) on `accent`.
        case pillPrimary
    }

    let variant: Variant
    var fullWidth = true
    /// Every full-size variant at the secondary height (52pt), for buttons side by side.
    var compact = false

    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(ButtonLabelStyle(iconSpacing: isPill ? Spacing.s6 : Spacing.s10))
            .textStyle(textStyle)
            .foregroundStyle(isEnabled ? foreground : Palette.inkMuted)
            .padding(.horizontal, isPill ? Spacing.s16 : Spacing.s20)
            .padding(.vertical, isPill ? Spacing.s10 : 0)
            .frame(maxWidth: fullWidth && !isPill ? .infinity : nil)
            .frame(minHeight: height)
            .background(isEnabled ? background : Palette.surfaceControl, in: shape)
            .contentShape(shape)
            .opacity(configuration.isPressed ? 0.8 : 1)
    }

    private var isPill: Bool {
        variant == .pill || variant == .pillPrimary
    }

    private var shape: AnyShape {
        isPill ? AnyShape(.capsule) : AnyShape(.rect(cornerRadius: Radius.lg))
    }

    private var height: CGFloat {
        if compact, !isPill, variant != .ghost { return Metrics.buttonSecondary }
        return switch variant {
        case .primary, .destructiveFill: Metrics.button
        case .secondary, .destructive: Metrics.buttonSecondary
        case .ghost, .pill, .pillPrimary: Metrics.touch
        }
    }

    private var textStyle: Typography {
        switch variant {
        case .primary, .destructiveFill, .pillPrimary: .button
        case .secondary, .destructive, .pill: .bodyStrong
        case .ghost: .button
        }
    }

    private var foreground: Color {
        switch variant {
        case .primary, .pillPrimary: Palette.onAccent
        case .secondary, .pill: Palette.ink
        case .destructive: Palette.record
        case .destructiveFill: Palette.onRecord
        case .ghost: Palette.inkMuted
        }
    }

    private var background: Color {
        switch variant {
        case .primary, .pillPrimary: Palette.accent
        case .secondary, .pill: Palette.surfaceControl
        case .destructive: Palette.recordSoft
        case .destructiveFill: Palette.recordFill
        case .ghost: .clear
        }
    }
}

extension ButtonStyle where Self == BlackBoxButtonStyle {
    static func blackBox(_ variant: BlackBoxButtonStyle.Variant, fullWidth: Bool = true, compact: Bool = false) -> Self {
        BlackBoxButtonStyle(variant: variant, fullWidth: fullWidth, compact: compact)
    }
}

/// Leading 18pt icon plus title, as the design's buttons lay them out.
private struct ButtonLabelStyle: LabelStyle {
    let iconSpacing: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: iconSpacing) {
            configuration.icon
                .imageScale(.small)
            configuration.title
        }
    }
}
