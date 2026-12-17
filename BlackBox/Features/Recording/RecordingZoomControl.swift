import SwiftUI

/// Device-backed zoom levels as HUD pills over the footage.
struct RecordingZoomControl: View {
    let zoomFactors: [CGFloat]
    let selectedZoomFactor: CGFloat
    let labelForZoomFactor: (CGFloat) -> String
    let onSelectZoomFactor: (CGFloat) -> Void

    var body: some View {
        if zoomFactors.count > 1 {
            HStack(spacing: Spacing.s4) {
                ForEach(zoomFactors, id: \.self) { factor in
                    let isSelected = abs(selectedZoomFactor - factor) < 0.05

                    Button(labelForZoomFactor(factor)) {
                        onSelectZoomFactor(factor)
                    }
                    .buttonStyle(.plain)
                    .textStyle(.numericLabel, weight: .semibold)
                    .foregroundStyle(isSelected ? Palette.onAccent : Palette.onHud)
                    .frame(minWidth: Metrics.touch, minHeight: Metrics.touch)
                    .background(isSelected ? Palette.accent : .clear, in: .circle)
                    .accessibilityLabel("Set zoom to \(labelForZoomFactor(factor))")
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(Spacing.s4)
            .background(Palette.hud, in: .capsule)
        }
    }
}
