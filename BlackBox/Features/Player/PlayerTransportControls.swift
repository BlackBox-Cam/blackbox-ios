import SwiftUI

/// Back 10 s, play or pause (an `accent` circle) and forward 10 s. On a drive, Mark sits at the
/// end and reads "Marked" at a marked moment.
struct PlayerTransportControls: View {
    struct Mark {
        let isMarked: Bool
        let isEnabled: Bool
        let action: () -> Void
    }

    let isPlaying: Bool
    let onSkipBack: () -> Void
    let onTogglePlay: () -> Void
    let onSkipForward: () -> Void
    var mark: Mark?

    var body: some View {
        Group {
            if let mark {
                HStack {
                    skipBack
                    Spacer(minLength: 0)
                    playPause(size: 64)
                    Spacer(minLength: 0)
                    skipForward
                    Spacer(minLength: 0)
                    markButton(mark)
                }
            } else {
                HStack(spacing: 36) {
                    skipBack
                    playPause(size: 76)
                    skipForward
                }
                .frame(maxWidth: .infinity)
            }
        }
        .buttonStyle(.plain)
    }

    private var skipBack: some View {
        Button("Back 10 seconds", systemImage: Icon.skipBack.systemName, action: onSkipBack)
            .labelStyle(.iconOnly)
            .font(.system(size: 28, weight: .regular))
            .foregroundStyle(Palette.ink)
            .frame(width: Metrics.button, height: Metrics.button)
            .contentShape(.circle)
    }

    private var skipForward: some View {
        Button("Forward 10 seconds", systemImage: Icon.skipForward.systemName, action: onSkipForward)
            .labelStyle(.iconOnly)
            .font(.system(size: 28, weight: .regular))
            .foregroundStyle(Palette.ink)
            .frame(width: Metrics.button, height: Metrics.button)
            .contentShape(.circle)
    }

    private func playPause(size: CGFloat) -> some View {
        Button(
            isPlaying ? "Pause" : "Play",
            systemImage: isPlaying ? Icon.pause.systemName : Icon.play.systemName,
            action: onTogglePlay
        )
        .labelStyle(.iconOnly)
        .font(.system(size: size * 0.37, weight: .bold))
        .foregroundStyle(Palette.onAccent)
        .contentTransition(.symbolEffect(.replace))
        .frame(width: size, height: size)
        .background(Palette.accent, in: .circle)
        .contentShape(.circle)
    }

    private func markButton(_ mark: Mark) -> some View {
        Button(action: mark.action) {
            Label(mark.isMarked ? "Marked" : "Mark", systemImage: Icon.moment.systemName)
                .textStyle(.body, weight: .bold)
                .foregroundStyle(mark.isMarked ? Palette.onAccent : Palette.ink)
                .padding(.horizontal, Spacing.s14)
                .frame(height: Metrics.touch)
                .background(mark.isMarked ? Palette.accent : Palette.surfaceControl, in: .capsule)
        }
        .disabled(!mark.isEnabled)
        .accessibilityLabel(mark.isMarked ? "Moment marked" : "Mark this moment")
    }
}
