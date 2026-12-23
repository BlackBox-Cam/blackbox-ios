import SwiftUI

/// The 28pt marker beside a planned trip's start, numbered stops and end. Stops show where the
/// trip is: planned (a plan-coloured ring), reached (filled), or skipped (a muted ring).
struct ItineraryMarker: View {
    enum Kind: Equatable {
        case start
        case stop(Int, StopState = .planned)
        case end
    }

    enum StopState: Equatable {
        case planned
        case reached
        case skipped
    }

    let kind: Kind
    var size: CGFloat = 28

    var body: some View {
        Group {
            switch kind {
            case .start:
                Circle()
                    .fill(Palette.accent)
                    .overlay(Circle().strokeBorder(Palette.accentSoft, lineWidth: size * 0.2))
            case .end:
                RoundedRectangle(cornerRadius: size * 0.28)
                    .fill(Palette.ink)
            case .stop(let number, let state):
                ZStack {
                    switch state {
                    case .planned:
                        Circle().fill(Palette.surface)
                        Circle().strokeBorder(Palette.part2, lineWidth: 2.5)
                    case .reached:
                        Circle().fill(Palette.accent)
                    case .skipped:
                        Circle().fill(Palette.surface)
                        Circle().strokeBorder(Palette.inkMuted, lineWidth: 2)
                    }
                    Text("\(number)")
                        .font(.custom(FontName.numericSemiBold, size: size * 0.46, relativeTo: .caption))
                        .foregroundStyle(color(for: state))
                }
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private func color(for state: StopState) -> Color {
        switch state {
        case .planned: Palette.part2
        case .reached: Palette.onAccent
        case .skipped: Palette.inkMuted
        }
    }
}
