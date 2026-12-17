import SwiftUI

/// The active step's glyph: a quarter arc of `accent` turning on a `surfaceControl` ring.
/// It holds still with Reduce Motion on.
struct LaunchStepSpinner: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isTurning = false

    var body: some View {
        ZStack {
            Circle()
                .stroke(Palette.surfaceControl, lineWidth: 3)

            Circle()
                .trim(from: 0, to: 0.25)
                .stroke(Palette.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .rotationEffect(.degrees(isTurning ? 360 : 0))
        }
        // The design's ring has a 9pt radius with a 3pt stroke inside a 24pt box.
        .padding(1.5)
        .task(id: reduceMotion) {
            guard !reduceMotion else {
                isTurning = false
                return
            }
            withAnimation(.linear(duration: 0.9).repeatForever(autoreverses: false)) {
                isTurning = true
            }
        }
    }
}
