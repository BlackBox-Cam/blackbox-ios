import SwiftUI

/// Icon-only buttons for rows, cards and navigation bars. The hit area is always
/// `Metrics.touch` (44pt) even when the glyph is smaller. Callers must provide an
/// accessibility label naming the action and its target ("Share clip").
struct IconButtonStyle: ButtonStyle {
    enum Variant {
        /// Bare glyph in `inkMuted` (or `ink` for a navigation-bar back arrow).
        case plain(emphasised: Bool)
        /// Glyph on a `surfaceControl` disc, as the sheet Close button.
        case filled
        /// A setting already applied: `accent` on `accentSoft`.
        case active
        /// Over footage: fixed dark glass with light glyph.
        case overFootage
    }

    let variant: Variant

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.iconOnly)
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(foreground)
            .frame(width: discSize, height: discSize)
            .background(background, in: discShape)
            .frame(minWidth: Metrics.touch, minHeight: Metrics.touch)
            .contentShape(.rect)
            .opacity(configuration.isPressed ? 0.7 : 1)
    }

    private var discSize: CGFloat? {
        switch variant {
        case .plain: nil
        case .filled, .active, .overFootage: 36
        }
    }

    private var discShape: AnyShape {
        switch variant {
        case .overFootage: AnyShape(.rect(cornerRadius: Radius.sm))
        default: AnyShape(.circle)
        }
    }

    private var foreground: Color {
        switch variant {
        case .plain(let emphasised): emphasised ? Palette.ink : Palette.inkMuted
        case .filled: Palette.ink
        case .active: Palette.accent
        case .overFootage: Palette.onFootage
        }
    }

    private var background: Color {
        switch variant {
        case .plain: .clear
        case .filled: Palette.surfaceControl
        case .active: Palette.accentSoft
        case .overFootage: Palette.footageBadge
        }
    }
}

extension ButtonStyle where Self == IconButtonStyle {
    static var icon: Self { IconButtonStyle(variant: .plain(emphasised: false)) }

    static func icon(_ variant: IconButtonStyle.Variant) -> Self {
        IconButtonStyle(variant: variant)
    }
}
