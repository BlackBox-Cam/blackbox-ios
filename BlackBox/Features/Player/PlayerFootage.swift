internal import AVFoundation
import SwiftUI

/// The video area: footage on `camera` (never themed), the date and speed stamp bottom left,
/// and the full-screen button top right.
struct PlayerFootage: View {
    let playerState: Loadable<AVPlayer>
    let stamp: String?
    var loadingMessage = "Loading video…"
    var onFullScreen: (() -> Void)?

    var body: some View {
        ZStack {
            Palette.camera

            switch playerState {
            case .idle, .loading:
                ProgressView(loadingMessage)
                    .tint(Palette.onFootage)
                    .foregroundStyle(Palette.onFootage)
            case .loaded(let player):
                PlayerSurface(player: player)
                    .accessibilityLabel("Video")
            case .failed(let message):
                ContentUnavailableView(
                    "Couldn't play this video",
                    systemImage: Icon.warning.systemName,
                    description: Text(message)
                )
                .foregroundStyle(Palette.onFootage)
            }
        }
        .overlay(alignment: .bottomLeading) {
            if let stamp {
                FootageBadge(text: stamp, isNumeric: true)
                    .padding(Spacing.s10)
                    .accessibilityHidden(true)
            }
        }
        .overlay(alignment: .topTrailing) {
            if let onFullScreen, case .loaded = playerState {
                Button("Full screen", systemImage: Icon.fullscreen.systemName, action: onFullScreen)
                    .buttonStyle(.icon(.overFootage))
                    .padding(Spacing.s4)
            }
        }
    }
}
