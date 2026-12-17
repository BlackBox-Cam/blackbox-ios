import SwiftUI

/// Full-screen playback: the footage fills the screen (turn the phone sideways for landscape),
/// with the stamp, a close button and the same scrubber and controls. Always dark, like footage.
struct PlayerFullScreenView: View {
    let viewModel: VideoPlayerViewModel
    let onClose: () -> Void

    var body: some View {
        ZStack {
            Palette.camera
                .ignoresSafeArea()

            PlayerFootage(playerState: viewModel.playerState, stamp: nil)
                .ignoresSafeArea()

            VStack(spacing: Spacing.s12) {
                HStack(alignment: .top) {
                    if let stamp = viewModel.footageStamp {
                        FootageBadge(text: stamp, isNumeric: true)
                            .accessibilityHidden(true)
                    }

                    Spacer()

                    Button("Close full screen", systemImage: Icon.close.systemName, action: onClose)
                        .buttonStyle(.icon(.overFootage))
                }

                Spacer()

                VStack(spacing: Spacing.s8) {
                    PlayerScrubber(
                        progress: viewModel.progressFraction,
                        segmentBoundaries: viewModel.segmentBoundaryFractions,
                        elapsed: viewModel.formattedElapsed,
                        remaining: viewModel.formattedRemaining,
                        accessibilityPosition: "\(viewModel.formattedElapsed) of \(viewModel.formattedSessionDuration)",
                        onBegin: viewModel.beginScrubbing,
                        onScrub: viewModel.scrub(toFraction:),
                        onEnd: viewModel.endScrubbing,
                        onSkip: viewModel.skip(by:)
                    )

                    PlayerTransportControls(
                        isPlaying: viewModel.isPlaying,
                        onSkipBack: { viewModel.skip(by: -VideoPlayerViewModel.skipInterval) },
                        onTogglePlay: viewModel.togglePlayPause,
                        onSkipForward: { viewModel.skip(by: VideoPlayerViewModel.skipInterval) }
                    )
                }
                .padding(Spacing.s16)
                .background(Palette.hud, in: .rect(cornerRadius: Radius.xl))
            }
            .padding(Spacing.s16)
        }
        .environment(\.colorScheme, .dark)
        .statusBarHidden()
    }
}
