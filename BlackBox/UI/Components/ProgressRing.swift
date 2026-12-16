import SwiftUI

/// How far a long operation (merge, export) has got: a ring with the percentage in
/// `progress-figure`, a title and an estimate under it. Always offer Cancel below where the
/// operation supports it. For storage levels use `MeterBar` instead.
struct ProgressRing: View {
    /// 0...1
    let progress: Double
    let title: String
    var detail: String?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: Spacing.s16) {
            ZStack {
                Circle()
                    .stroke(Palette.surfaceControl, lineWidth: 12)

                Circle()
                    .trim(from: 0, to: clampedProgress)
                    .stroke(Palette.accent, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: clampedProgress)

                Text(clampedProgress.formatted(.percent.precision(.fractionLength(0))))
                    .textStyle(.progressFigure)
                    .foregroundStyle(Palette.ink)
                    .contentTransition(.numericText())
            }
            .frame(width: 168, height: 168)
            .accessibilityElement()
            .accessibilityLabel(title)
            .accessibilityValue(clampedProgress.formatted(.percent.precision(.fractionLength(0))))

            VStack(spacing: Spacing.s4) {
                Text(title)
                    .textStyle(.headline)
                    .foregroundStyle(Palette.ink)

                if let detail {
                    Text(detail)
                        .textStyle(.caption)
                        .foregroundStyle(Palette.inkMuted)
                }
            }
            .multilineTextAlignment(.center)
        }
    }

    private var clampedProgress: Double {
        min(max(progress, 0), 1)
    }
}

#Preview {
    ProgressRing(progress: 0.62, title: "Merging 3 clips", detail: "About 20 seconds left")
        .padding()
        .background(Palette.surface)
}
