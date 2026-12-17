internal import AVFoundation
import SwiftUI

/// The footage above the strip (197pt, `lg` corners) with a "Play selection" button that plays
/// from the start handle to the end handle.
struct TrimPreview: View {
    let player: AVPlayer?
    let isPlaying: Bool
    let onTogglePlayback: () -> Void

    var body: some View {
        ZStack {
            Palette.camera

            if let player {
                PlayerSurface(player: player)
                    .accessibilityHidden(true)

                Button(
                    isPlaying ? "Pause" : "Play selection",
                    systemImage: isPlaying ? Icon.pause.systemName : Icon.play.systemName,
                    action: onTogglePlayback
                )
                .labelStyle(.iconOnly)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(Palette.onFootage)
                .frame(width: Metrics.button, height: Metrics.button)
                .background(Palette.footageBadge, in: .circle)
                .contentShape(.circle)
                .buttonStyle(.plain)
            } else {
                ProgressView()
                    .tint(Palette.onFootage)
            }
        }
        .frame(height: 197)
        .clipShape(.rect(cornerRadius: Radius.lg))
    }
}
