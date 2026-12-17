internal import AVFoundation
import SwiftUI

/// The joined parts playing above the timeline (190pt, `lg` corners), with which part is on
/// screen in the corner and a play / pause button.
struct MergeReviewPreviewView: View {
    let player: AVPlayer
    let isReady: Bool
    let isPlaying: Bool
    let badge: String?
    let onTogglePlayback: () -> Void

    var body: some View {
        ZStack {
            Palette.camera

            PlayerSurface(player: player)
                .accessibilityHidden(true)

            if isReady {
                Button(
                    isPlaying ? "Pause preview" : "Play preview",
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
                    .accessibilityLabel("Preparing preview")
            }
        }
        .overlay(alignment: .topLeading) {
            if let badge {
                FootageBadge(text: badge)
                    .padding(Spacing.s10)
            }
        }
        .frame(height: 190)
        .clipShape(.rect(cornerRadius: Radius.lg))
    }
}
