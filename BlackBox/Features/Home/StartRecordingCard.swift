import SwiftUI

/// Home's hero card: the Start button (the largest target in the app), a one-line
/// instruction, and chips for the current recording setup.
struct StartRecordingCard: View {
    let setupChips: [String]
    let onStart: () -> Void

    var body: some View {
        VStack(spacing: Spacing.s16) {
            StartButton(action: onStart)

            VStack(spacing: 3) {
                Text("Tap to start recording")
                    .font(Typography.navTitle.font(weight: .semibold))
                    .foregroundStyle(Palette.ink)

                Text("Video is saved on this phone. Apple location services may receive coordinates to look up place names.")
                    .textStyle(.caption)
                    .foregroundStyle(Palette.inkMuted)
            }
            .multilineTextAlignment(.center)

            HStack(spacing: Spacing.s6) {
                ForEach(setupChips, id: \.self) { chip in
                    StatusChip(text: chip)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Recording setup: \(setupChips.joined(separator: ", "))")
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 26)
        .padding([.horizontal, .bottom], Spacing.s20)
        .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.xxl))
    }
}

/// `size-start` (168pt): a `recordSoft` ring around a 128pt `recordFill` core with a white dot
/// and "Start". There is exactly one in the app; never shrink it.
private struct StartButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(Palette.recordSoft)
                .frame(width: Metrics.start, height: Metrics.start)
                .overlay {
                    VStack(spacing: Spacing.s4) {
                        Circle()
                            .fill(Palette.onRecord)
                            .frame(width: 22, height: 22)

                        Text("Start")
                            .font(.custom(FontName.sansBold, size: 20, relativeTo: .title3))
                            .tracking(0.2)
                    }
                    .foregroundStyle(Palette.onRecord)
                    .frame(width: 128, height: 128)
                    .background(Palette.recordFill, in: .circle)
                }
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Start recording")
    }
}

#Preview {
    StartRecordingCard(setupChips: ["1080p · 30 fps", "Rear camera", "Audio on"], onStart: {})
        .padding()
        .background(Palette.surface)
}
