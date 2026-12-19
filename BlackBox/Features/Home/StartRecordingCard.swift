import SwiftUI

struct StartRecordingCard: View {
    @Binding var mode: TripRecordingMode
    let onStart: () -> Void

    var body: some View {
        VStack(spacing: Spacing.s14) {
            RecordingModeControl(mode: $mode)
            StartButton(label: mode == .video ? "Start recording" : "Start a trip", action: onStart)

            VStack(spacing: 3) {
                Text(mode == .video ? "Tap to start recording" : "Tap to start a trip")
                    .font(Typography.navTitle.font(weight: .semibold))
                    .foregroundStyle(Palette.ink)
                Text(mode == .video
                     ? "Video with speed, place name and coordinates"
                     : "Route, speed and distance. No camera or microphone.")
                    .textStyle(.caption)
                    .foregroundStyle(Palette.inkMuted)
            }
            .multilineTextAlignment(.center)
        }
        .cardStyle(.hero)
    }
}

struct RecordingModeControl: View {
    @Binding var mode: TripRecordingMode

    var body: some View {
        HStack(spacing: Spacing.s4) {
            segment("Video", icon: "video", value: .video)
            segment("Trip only", icon: Icon.route.systemName, value: .noMedia)
        }
        .padding(Spacing.s4)
        .background(Palette.surfaceControl, in: .rect(cornerRadius: Radius.md))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Recording mode")
    }

    private func segment(_ title: LocalizedStringKey, icon: String, value: TripRecordingMode) -> some View {
        Button {
            mode = value
        } label: {
            Label(title, systemImage: icon)
                .textStyle(.bodyStrong)
                .foregroundStyle(mode == value ? Palette.accent : Palette.inkMuted)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(mode == value ? Palette.accentSoft : Color.clear, in: .rect(cornerRadius: Radius.sm))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(mode == value ? .isSelected : [])
    }
}

/// `size-start` (168pt): a `recordSoft` ring around a 128pt `recordFill` core with a white dot
/// and "Start". There is exactly one in the app; never shrink it.
private struct StartButton: View {
    let label: LocalizedStringKey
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
        .accessibilityLabel(label)
    }
}

#Preview {
    StartRecordingCard(mode: .constant(.video), onStart: {})
        .padding()
        .background(Palette.surface)
}
