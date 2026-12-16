import SwiftUI
import AVKit

struct VideoPlayerView: View {
    @State private var viewModel: VideoPlayerViewModel

    let onTrim: (() -> Void)?
    let onMerge: (() -> Void)?
    let onShare: ((ShareConfirmationItem) -> Void)?

    init(
        viewModel: VideoPlayerViewModel,
        onTrim: (() -> Void)? = nil,
        onMerge: (() -> Void)? = nil,
        onShare: ((ShareConfirmationItem) -> Void)? = nil
    ) {
        _viewModel = State(wrappedValue: viewModel)
        self.onTrim = onTrim
        self.onMerge = onMerge
        self.onShare = onShare
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s20) {
            PlayerHeader(
                title: viewModel.formattedSessionDate,
                subtitle: viewModel.formattedSessionDuration
            )
            .padding(.horizontal, Spacing.s20)

            PlayerContent(playerState: viewModel.playerState)
                .aspectRatio(16 / 9, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .background(Palette.camera)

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
        .task {
            viewModel.onAppear()
        }
    }

    private var hasTools: Bool {
        onTrim != nil || onMerge != nil || onShare != nil
    }
}

/// "Today, 08:12" in `nav-title` with the duration under it.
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

/// The video area: always on `camera`, which never changes with the theme.
private struct PlayerContent: View {
    let playerState: Loadable<AVPlayer>

    var body: some View {
        switch playerState {
        case .idle, .loading:
            ProgressView("Loading video…")
                .tint(Palette.onFootage)
                .foregroundStyle(Palette.onFootage)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .loaded(let player):
            VideoPlayerRepresentable(player: player)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
            ContentUnavailableView(
                "Couldn't play this video",
                systemImage: Icon.warning.systemName,
                description: Text(message)
            )
            .foregroundStyle(Palette.onFootage)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

#Preview {
    NavigationStack {
        VideoPlayerView(
            viewModel: VideoPlayerViewModel(
                sessionId: "example",
                database: try! DatabaseManager()
            ), 
            onTrim: {},
            onMerge: {},
            onShare: { _ in }
        )
    }
}
