import SwiftUI

/// The design system's Card: one topic on `surfaceRaised`, separated from the screen by tone alone
/// (no borders, shadows or coloured edges).
enum CardEmphasis {
    /// `radius-xl`, for ordinary cards (last drive, storage).
    case standard
    /// `radius-2xl`, for the Home hero card.
    case hero
}

private struct CardStyle: ViewModifier {
    let emphasis: CardEmphasis

    func body(content: Content) -> some View {
        content
            .padding(.vertical, Spacing.s16)
            .padding(.horizontal, emphasis == .hero ? Spacing.s20 : 18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.surfaceRaised, in: .rect(cornerRadius: cornerRadius))
    }

    private var cornerRadius: CGFloat {
        switch emphasis {
        case .standard: Radius.xl
        case .hero: Radius.xxl
        }
    }
}

extension View {
    func cardStyle(_ emphasis: CardEmphasis = .standard) -> some View {
        modifier(CardStyle(emphasis: emphasis))
    }
}
