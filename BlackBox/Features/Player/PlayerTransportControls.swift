import SwiftUI

/// Back 10 s, play or pause (76pt `accent` circle) and forward 10 s.
struct PlayerTransportControls: View {
    let isPlaying: Bool
    let onSkipBack: () -> Void
    let onTogglePlay: () -> Void
    let onSkipForward: () -> Void

    var body: some View {
        HStack(spacing: 36) {
            Button("Back 10 seconds", systemImage: Icon.skipBack.systemName, action: onSkipBack)
                .labelStyle(.iconOnly)
                .font(.system(size: 28, weight: .regular))
                .foregroundStyle(Palette.ink)
                .frame(width: Metrics.button, height: Metrics.button)
                .contentShape(.circle)

            Button(
                isPlaying ? "Pause" : "Play",
                systemImage: isPlaying ? Icon.pause.systemName : Icon.play.systemName,
                action: onTogglePlay
            )
            .labelStyle(.iconOnly)
            .font(.system(size: 28, weight: .bold))
            .foregroundStyle(Palette.onAccent)
            .contentTransition(.symbolEffect(.replace))
            .frame(width: 76, height: 76)
            .background(Palette.accent, in: .circle)
            .contentShape(.circle)

            Button("Forward 10 seconds", systemImage: Icon.skipForward.systemName, action: onSkipForward)
                .labelStyle(.iconOnly)
                .font(.system(size: 28, weight: .regular))
                .foregroundStyle(Palette.ink)
                .frame(width: Metrics.button, height: Metrics.button)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
    }
}
