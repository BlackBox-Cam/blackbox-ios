import SwiftUI

/// Which camera a video drive records: the road (Rear), the cabin (Front) or both at once.
enum VideoCameraChoice: CaseIterable, Hashable {
    case rear
    case front
    case both

    var title: LocalizedStringKey {
        switch self {
        case .rear: "Rear"
        case .front: "Front"
        case .both: "Both"
        }
    }
}

struct StartRecordingCard: View {
    @Binding var mode: TripRecordingMode
    @Binding var camera: VideoCameraChoice
    /// False on iPhones that can't record both cameras: Both is shown but disabled.
    var bothCamerasSupported = DualCameraDevices.isSupported
    let onStart: () -> Void

    var body: some View {
        VStack(spacing: Spacing.s12) {
            RecordingModeControl(mode: $mode)
            if mode == .video {
                CameraChoiceRow(camera: $camera, bothCamerasSupported: bothCamerasSupported)
            }
            StartButton(label: mode == .video ? "Start recording video" : "Start trip without video", action: onStart)

            VStack(spacing: 3) {
                Text(mode == .video ? "Tap to start recording" : "Tap to start a trip")
                    .font(Typography.navTitle.font(weight: .semibold))
                    .foregroundStyle(Palette.ink)
                Text(modeText)
                    .textStyle(.caption)
                    .foregroundStyle(Palette.inkMuted)
                    .lineSpacing(2)
                    .padding(.horizontal, Spacing.s6)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.center)
        }
        .padding(.top, Spacing.s16)
        .padding(.bottom, 18)
        .padding(.horizontal, Spacing.s20)
        .frame(maxWidth: .infinity)
        .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.xxl))
    }

    private var modeText: LocalizedStringKey {
        guard mode == .video else { return "Route, speed and distance. Add photos or short clips as you go." }
        switch camera {
        case .both: return "Road and cabin together. Saved as Rear only, Front only and Combined."
        case .front: return "Front camera only, facing the cabin."
        case .rear:
            return bothCamerasSupported
                ? "Video with speed, place name and coordinates"
                : "Both cameras at once isn’t available on this iPhone."
        }
    }
}

/// "Camera  [Rear | Front | Both]": a compact segmented row under Video, 34pt segments in a
/// 3pt-padded `surfaceControl` track.
private struct CameraChoiceRow: View {
    @Binding var camera: VideoCameraChoice
    let bothCamerasSupported: Bool

    var body: some View {
        HStack(spacing: Spacing.s10) {
            Text("Camera")
                .textStyle(.label, weight: .medium)
                .foregroundStyle(Palette.inkMuted)
                .frame(width: 52, alignment: .leading)
                .accessibilityHidden(true)

            HStack(spacing: 3) {
                ForEach(VideoCameraChoice.allCases, id: \.self) { choice in
                    segment(choice)
                }
            }
            .padding(3)
            .background(Palette.surfaceControl, in: .rect(cornerRadius: 13))
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Camera")
        }
    }

    private func segment(_ choice: VideoCameraChoice) -> some View {
        let isSelected = camera == choice
        let isDisabled = choice == .both && !bothCamerasSupported
        let hint: String = isDisabled ? "Not available on this iPhone" : ""
        return Button {
            camera = choice
        } label: {
            Text(choice.title)
                .textStyle(.caption, weight: .semibold)
                .foregroundStyle(isSelected ? Palette.ink : Palette.inkMuted)
                .frame(maxWidth: .infinity, minHeight: 34)
                .background(isSelected ? Palette.surfaceRaised : Color.clear, in: .rect(cornerRadius: Radius.sm))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.4 : 1)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityHint(hint)
    }
}

struct RecordingModeControl: View {
    @Binding var mode: TripRecordingMode
    /// Home shows an icon beside each label; the planner's "Record as" shows labels only.
    var showsIcons = true

    var body: some View {
        HStack(spacing: Spacing.s4) {
            segment("Video", icon: Icon.camera.systemName, value: .video)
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
            Group {
                if showsIcons {
                    Label(title, systemImage: icon)
                        .labelStyle(SegmentLabelStyle())
                } else {
                    Text(title)
                }
            }
            .textStyle(.body, weight: .semibold)
            .foregroundStyle(mode == value ? Palette.ink : Palette.inkMuted)
            .frame(maxWidth: .infinity, minHeight: Metrics.touch)
            .background(mode == value ? Palette.surfaceRaised : Color.clear, in: .rect(cornerRadius: 11))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(mode == value ? .isSelected : [])
    }
}

/// Icon and title 7pt apart, as the design's segments space them.
private struct SegmentLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 7) {
            configuration.icon
            configuration.title
        }
    }
}

/// `size-start` (156pt): a `recordSoft` ring around a 120pt `recordFill` core with a white dot
/// and "Start". There is exactly one in the app.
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
                            .frame(width: 20, height: 20)

                        Text("Start")
                            .font(.custom(FontName.sansBold, size: 20, relativeTo: .title3))
                            .tracking(0.2)
                    }
                    .foregroundStyle(Palette.onRecord)
                    .frame(width: 120, height: 120)
                    .background(Palette.recordFill, in: .circle)
                }
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

#Preview {
    StartRecordingCard(mode: .constant(.video), camera: .constant(.both), onStart: {})
        .padding()
        .background(Palette.surface)
}
