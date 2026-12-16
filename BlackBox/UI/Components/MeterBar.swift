import SwiftUI

/// The design system's ProgressBar: how full something is, mainly storage.
/// 8pt tall, `surfaceControl` track, fully rounded fill.
struct MeterBar: View {
    /// 0...1
    let fraction: Double
    let accessibilityLabel: String
    var tint: Color = Palette.accent

    var body: some View {
        Capsule()
            .fill(Palette.surfaceControl)
            .frame(height: Metrics.progressHeight)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    Capsule()
                        .fill(tint)
                        .frame(width: proxy.size.width * clampedFraction)
                }
            }
            .clipShape(.capsule)
            .accessibilityElement()
            .accessibilityLabel(accessibilityLabel)
            .accessibilityValue(clampedFraction.formatted(.percent.precision(.fractionLength(0))))
    }

    private var clampedFraction: Double {
        min(max(fraction, 0), 1)
    }
}

#Preview {
    MeterBar(fraction: 0.31, accessibilityLabel: "Storage used")
        .padding()
        .background(Palette.surfaceRaised)
}
