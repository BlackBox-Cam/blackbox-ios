import SwiftUI

/// The recording Stop control (`size-stop`, 92pt): a white rounded square on `recordFill` with
/// a bold "Stop" caption. Stopping always saves, so it never asks for confirmation.
struct StopButton: View {
    var accessibilityLabel: LocalizedStringKey = "Stop and save"
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: Spacing.s6) {
                RoundedRectangle(cornerRadius: 7)
                    .fill(Palette.onRecord)
                    .frame(width: 30, height: 30)
                    .frame(width: Metrics.stop, height: Metrics.stop)
                    .background(Palette.recordFill, in: .circle)

                Text("Stop")
                    .textStyle(.label, weight: .bold)
                    .foregroundStyle(Palette.ink)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityHint("Ends the drive. Stopping always saves it.")
    }
}
