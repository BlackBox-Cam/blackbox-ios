import SwiftUI

struct VideoPlayerView: View {
    @State private var viewModel: VideoPlayerViewModel
    @State private var isFullScreen = false

    let onTrim: (() -> Void)?
    let onMerge: (() -> Void)?
    let onShare: ((ShareConfirmationItem) -> Void)?
    /// Set when the clip was just merged: confirms it was saved and lists its parts.
    let mergeSummary: MergedClipSummary?

    init(
        viewModel: VideoPlayerViewModel,
        onTrim: (() -> Void)? = nil,
        onMerge: (() -> Void)? = nil,
        onShare: ((ShareConfirmationItem) -> Void)? = nil,
        mergeSummary: MergedClipSummary? = nil
    ) {
        _viewModel = State(wrappedValue: viewModel)
        self.onTrim = onTrim
        self.onMerge = onMerge
        self.onShare = onShare
        self.mergeSummary = mergeSummary
    }

    var body: some View {
        VStack(spacing: 18) {
            PlayerHeader(
                title: mergeSummary == nil ? viewModel.formattedSessionDate : "Merged clip",
                subtitle: mergeSummary == nil
                    ? viewModel.formattedSubtitle
                    : "\(viewModel.formattedSessionDate) · \(viewModel.formattedSubtitle)"
            )
            .padding(.horizontal, Spacing.s20)

            if mergeSummary != nil {
                Label("Merged and saved to Clips", systemImage: Icon.check.systemName)
                    .textStyle(.body, weight: .semibold)
                    .foregroundStyle(Palette.accent)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Spacing.s14)
                    .padding(.vertical, Spacing.s10)
                    .background(Palette.accentSoft, in: .rect(cornerRadius: Radius.md))
                    .padding(.horizontal, Spacing.s20)
            }

            PlayerFootage(
                playerState: viewModel.playerState,
                stamp: viewModel.footageStamp,
                onFullScreen: { isFullScreen = true }
            )
            .aspectRatio(16 / 9, contentMode: .fit)
            .frame(maxWidth: .infinity)

            if case .loaded = viewModel.playerState {
                VStack(spacing: 18) {
                    PlayerScrubber(
                        progress: viewModel.progressFraction,
                        segmentBoundaries: mergeSummary == nil ? viewModel.segmentBoundaryFractions : [],
                        partFractions: partFractions,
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

                    if let reading = viewModel.currentReading {
                        PlayerLiveStats(
                            reading: reading,
                            unitLabel: viewModel.speedUnitLabel,
                            formatSpeed: viewModel.formattedSpeedValue
                        )
                    }

                    if let mergeSummary {
                        MergedClipPartsCard(summary: mergeSummary)
                    }
                }
                .padding(.horizontal, Spacing.s20)
            }

            Spacer(minLength: 0)

            if hasTools {
                HStack {
                    if let onTrim {
                        PlayerToolButton(title: "Trim", icon: .scissors, action: onTrim)
                            .accessibilityLabel("Trim this video")
                    }

                    if let onMerge {
                        PlayerToolButton(title: "Merge", icon: .merge, action: onMerge)
                            .accessibilityLabel("Merge with other drives")
                    }

                    if let onShare {
                        PlayerToolButton(title: "Share", icon: .share) {
                            guard let item = viewModel.shareConfirmationItem else { return }
                            onShare(item)
                        }
                        .accessibilityLabel("Share this video")
                    }
                }
                .padding(.horizontal, Spacing.s20)
                .padding(.bottom, Spacing.s8)
            }
        }
        .padding(.top, Spacing.s8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .screenBackground()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .fullScreenCover(isPresented: $isFullScreen) {
            PlayerFullScreenView(viewModel: viewModel) {
                isFullScreen = false
            }
        }
        .task {
            viewModel.onAppear()
        }
        .onDisappear {
            // Leaving the screen stops playback; opening full screen doesn't.
            if !isFullScreen {
                viewModel.pause()
            }
        }
    }

    /// Each merged part's share of the clip, for the coloured scrubber.
    private var partFractions: [Double] {
        guard let mergeSummary, mergeSummary.totalDurationSeconds > 0 else { return [] }
        return mergeSummary.parts.map { $0.durationSeconds / mergeSummary.totalDurationSeconds }
    }

    private var hasTools: Bool {
        onTrim != nil || onMerge != nil || onShare != nil
    }
}

/// "Today, 08:12" in `nav-title`, with "42:18 · 9 segments joined" under it.
private struct PlayerHeader: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .textStyle(.navTitle)
                .foregroundStyle(Palette.ink)
                .accessibilityAddTraits(.isHeader)

            Text(subtitle)
                .textStyle(.numericLabel)
                .foregroundStyle(Palette.inkMuted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    NavigationStack {
        VideoPlayerView(
            viewModel: VideoPlayerViewModel(
                sessionId: "example",
                database: try! DatabaseManager(),
                appSettings: AppSettings()
            ),
            onTrim: {},
            onMerge: {},
            onShare: { _ in }
        )
    }
}
