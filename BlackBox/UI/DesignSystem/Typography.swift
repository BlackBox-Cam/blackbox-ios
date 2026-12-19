import SwiftUI

/// The BlackBox type scale.
///
/// Two bundled families: Inter (`sans`) for words and Space Grotesk (`numeric`, tabular figures)
/// for every number a driver reads. Sizes are the design's base sizes at the default content
/// size; each scales with Dynamic Type relative to the closest system text style.
enum Typography: CaseIterable {
    // Numbers
    case speedHero
    case progressFigure
    case statLarge
    case stat
    case statSmall
    case numericLabel
    case timestamp

    // Words
    case titleXL
    case titleLarge
    case title
    case headline
    case navTitle
    case button
    case bodyStrong
    case body
    case caption
    case label
    case tabLabel

    /// The two families of the type scale.
    enum Family {
        case sans
        case numeric
    }

    /// The bundled weights. Inter ships 500/600/700; Space Grotesk 500/600.
    enum Weight {
        case medium
        case semibold
        case bold
    }

    var font: Font {
        font(weight: defaultWeight)
    }

    /// The style's size and Dynamic Type scaling with a different bundled weight,
    /// for the few places the design overrides a style's weight (e.g. a 600 caption).
    func font(weight: Weight) -> Font {
        let font = Font.custom(Self.fontName(family: family, weight: weight), size: size, relativeTo: relativeStyle)
        return family == .numeric ? font.monospacedDigit() : font
    }

    static func fontName(family: Family, weight: Weight) -> String {
        switch (family, weight) {
        case (.sans, .medium): FontName.sansMedium
        case (.sans, .semibold): FontName.sansSemiBold
        case (.sans, .bold): FontName.sansBold
        case (.numeric, .medium): FontName.numericMedium
        // Space Grotesk is bundled up to 600; the design never sets numbers in 700.
        case (.numeric, .semibold), (.numeric, .bold): FontName.numericSemiBold
        }
    }

    /// Letter spacing in points (the design specifies it in `em`).
    var tracking: CGFloat {
        switch self {
        case .speedHero: size * -0.03
        case .timestamp: size * 0.04
        case .titleXL, .titleLarge, .title: size * -0.02
        default: 0
        }
    }

    var size: CGFloat {
        switch self {
        case .speedHero: 76
        case .progressFigure: 44
        case .statLarge: 24
        case .stat: 20
        case .statSmall: 18
        case .numericLabel: 13
        case .timestamp: 12
        case .titleXL: 30
        case .titleLarge: 26
        case .title: 24
        case .headline: 20
        case .navTitle: 17
        case .button: 16
        case .bodyStrong: 15
        case .body: 14
        case .caption: 13
        case .label: 12
        case .tabLabel: 11
        }
    }

    var family: Family {
        switch self {
        case .speedHero, .progressFigure, .statLarge, .stat, .statSmall, .numericLabel, .timestamp:
            .numeric
        default:
            .sans
        }
    }

    var defaultWeight: Weight {
        switch self {
        case .speedHero, .progressFigure, .statLarge, .stat, .statSmall, .bodyStrong, .label, .tabLabel:
            .semibold
        case .numericLabel, .timestamp, .body, .caption:
            .medium
        case .titleXL, .titleLarge, .title, .headline, .navTitle, .button:
            .bold
        }
    }

    private var relativeStyle: Font.TextStyle {
        switch self {
        case .speedHero, .progressFigure, .titleXL: .largeTitle
        case .titleLarge, .title, .statLarge: .title
        case .headline, .stat: .title3
        case .navTitle, .button, .statSmall: .headline
        case .bodyStrong, .body: .subheadline
        case .caption, .numericLabel: .footnote
        case .label, .timestamp: .caption
        case .tabLabel: .caption2
        }
    }
}

/// PostScript names of the fonts bundled in `Resources/Fonts` and listed under `UIAppFonts`.
nonisolated enum FontName {
    static let sansMedium = "Inter-Medium"
    static let sansSemiBold = "Inter-SemiBold"
    static let sansBold = "Inter-Bold"
    static let numericMedium = "SpaceGrotesk-Medium"
    static let numericSemiBold = "SpaceGrotesk-SemiBold"
}

private struct TypographyModifier: ViewModifier {
    let style: Typography
    let weight: Typography.Weight?

    func body(content: Content) -> some View {
        content
            .font(style.font(weight: weight ?? style.defaultWeight))
            .tracking(style.tracking)
    }
}

extension View {
    /// Applies a BlackBox text style: font, Dynamic Type scaling and letter spacing.
    /// Pass `weight` only where the design overrides the style's own weight.
    func textStyle(_ style: Typography, weight: Typography.Weight? = nil) -> some View {
        modifier(TypographyModifier(style: style, weight: weight))
    }
}
