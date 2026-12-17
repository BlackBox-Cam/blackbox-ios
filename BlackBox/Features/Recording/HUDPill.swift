import SwiftUI

/// A pill over live footage (REC, PAUSED, Muted). Uses `hud` with `onHud` text, so it follows
/// the theme while the footage never does.
struct HUDPill<Content: View>: View {
    /// Text and icon colour; `warning` for weak states such as Finding GPS.
    var foreground: Color = Palette.onHud
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: 7) {
            content
        }
        .textStyle(.caption, weight: .semibold)
        .foregroundStyle(foreground)
        .padding(.horizontal, Spacing.s12)
        .padding(.vertical, Spacing.s8)
        .background(Palette.hud, in: .capsule)
    }
}

/// The REC dot. It blinks while recording; under Reduce Motion it stays solid.
struct RecordingDot: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if reduceMotion {
            dot
        } else {
            PhaseAnimator([1.0, 0.25]) { opacity in
                dot.opacity(opacity)
            } animation: { _ in
                .easeInOut(duration: 0.8)
            }
        }
    }

    private var dot: some View {
        Circle()
            .fill(Palette.record)
            .frame(width: 9, height: 9)
            .accessibilityHidden(true)
    }
}
