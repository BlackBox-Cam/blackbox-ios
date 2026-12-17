import SwiftUI

/// The recording control panel: Mute, Stop and Pause, each one tap with a visible caption.
/// Stop is the biggest and sits in the middle; stopping always saves, with no confirmation.
struct RecordingBottomControls: View {
    /// "Segment 5 · last saved 1 min ago" for a given moment, re-read every few seconds.
    let segmentStatus: (Date) -> String
    /// Distance so far, "7.9 km".
    let distance: String
    let isMuted: Bool
    let sessionState: ActiveSessionViewModel.SessionState
    let onToggleMute: () -> Void
    let onTogglePause: () -> Void
    let onStop: () -> Void

    var body: some View {
        VStack(spacing: Spacing.s14) {
            HStack {
                TimelineView(.periodic(from: .now, by: 5)) { context in
                    Text(segmentStatus(context.date))
                }

                Spacer(minLength: Spacing.s8)

                Text(distance)
                    .textStyle(.timestamp)
                    .accessibilityLabel("\(distance) driven")
            }
            .textStyle(.label, weight: .medium)
            .foregroundStyle(Palette.inkMuted)
            .lineLimit(1)

            HStack {
                RecordingControlButton(
                    title: isMuted ? "Unmute" : "Mute",
                    icon: isMuted ? .micOff : .mic,
                    isOn: isMuted,
                    action: onToggleMute
                )
                .accessibilityLabel(isMuted ? "Unmute audio" : "Mute audio")
                .sensoryFeedback(.selection, trigger: isMuted)

                Spacer()

                Button(action: onStop) {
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
                .accessibilityLabel("Stop and save")
                .accessibilityHint("Ends the drive. Stopping always saves it.")

                Spacer()

                RecordingControlButton(
                    title: sessionState == .paused ? "Resume" : "Pause",
                    icon: sessionState == .paused ? .resume : .pause,
                    isOn: sessionState == .paused,
                    action: onTogglePause
                )
                .accessibilityLabel(sessionState == .paused ? "Resume recording" : "Pause recording")
                .sensoryFeedback(.impact, trigger: sessionState)
            }
        }
        .padding(.top, 18)
        .padding(.horizontal, Spacing.s28)
        .padding(.bottom, Spacing.s16)
        .background {
            // Extends under the home indicator so the panel reaches the screen edge.
            UnevenRoundedRectangle(topLeadingRadius: Radius.xxl, topTrailingRadius: Radius.xxl)
                .fill(Palette.surface)
                .ignoresSafeArea(edges: .bottom)
        }
    }
}

/// A `size-control` (64pt) disc with its caption. A control that is on (muted, paused)
/// uses `accentSoft` with `accent` and changes its caption, not just its colour.
private struct RecordingControlButton: View {
    let title: String
    let icon: Icon
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: Spacing.s6) {
                Image(systemName: icon.systemName)
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(isOn ? Palette.accent : Palette.ink)
                    .frame(width: Metrics.control, height: Metrics.control)
                    .background(isOn ? Palette.accentSoft : Palette.surfaceControl, in: .circle)

                Text(title)
                    .textStyle(.label)
                    .foregroundStyle(Palette.ink)
            }
            .frame(width: 72)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}
