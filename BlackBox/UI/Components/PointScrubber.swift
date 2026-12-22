import SwiftUI

/// The speed chart's slider, as the design draws it: a plain 6pt `surfaceControl` track with no
/// fill, and a 24pt `surfaceRaised` thumb ringed in `accent` (muted until a point is chosen).
/// Tap or drag anywhere on its 44pt height to move to a point; VoiceOver adjusts it a point at a time.
struct PointScrubber: View {
    /// The chosen point, from 0; `nil` until one is chosen, with the thumb resting at the start.
    let index: Int?
    let count: Int
    let accessibilityValue: String
    let onChange: (Int) -> Void

    private static let thumbSize: CGFloat = 24
    private static let ringWidth: CGFloat = 3

    var body: some View {
        GeometryReader { proxy in
            let travel = max(proxy.size.width - Self.thumbSize, 0)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Palette.surfaceControl)
                    .frame(height: 6)

                Circle()
                    .fill(Palette.surfaceRaised)
                    .overlay {
                        Circle().strokeBorder(index == nil ? Palette.inkMuted : Palette.accent, lineWidth: Self.ringWidth)
                    }
                    .frame(width: Self.thumbSize, height: Self.thumbSize)
                    .offset(x: travel * fraction)
            }
            .frame(maxHeight: .infinity)
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        guard travel > 0 else { return }
                        let position = min(max(0, (drag.location.x - Self.thumbSize / 2) / travel), 1)
                        let chosen = Int((position * Double(count - 1)).rounded())
                        if chosen != index { onChange(chosen) }
                    }
            )
        }
        .frame(height: Metrics.touch)
        .accessibilityElement()
        .accessibilityLabel("Scrub saved speed points")
        .accessibilityValue(accessibilityValue)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: onChange(min((index ?? -1) + 1, count - 1))
            case .decrement: onChange(max((index ?? 1) - 1, 0))
            @unknown default: break
            }
        }
    }

    private var fraction: CGFloat {
        guard let index, count > 1 else { return 0 }
        return CGFloat(index) / CGFloat(count - 1)
    }
}
