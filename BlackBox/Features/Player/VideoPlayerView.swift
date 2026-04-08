import SwiftUI
import AVKit

struct VideoPlayerView: View {
    @State private var viewModel: VideoPlayerViewModel
    @Environment(\.dismiss) private var dismiss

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
        VStack(spacing: 0) {
            header
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Close") {
                    dismiss()
                }
                .minimumTouchTarget()
            }

            ToolbarItemGroup(placement: .topBarTrailing) {
                if let onTrim {
                    Button("Trim", systemImage: "scissors") {
                        onTrim()
                    }
                    .minimumTouchTarget()
                }

                if let onMerge {
                    Button("Merge", systemImage: "square.stack.3d.down.right") {
                        onMerge()
                    }
                    .minimumTouchTarget()
                }

                if let onShare {
                    Button("Share", systemImage: "square.and.arrow.up") {
                        guard let item = viewModel.shareConfirmationItem else { return }
                        onShare(item)
                    }
                    .minimumTouchTarget()
                }
            }
        }
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            viewModel.onAppear()
        }
    }

    private var header: some View {
        VStack(spacing: 4) {
            Text(viewModel.formattedSessionDate)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)

            Text(viewModel.formattedSessionDuration)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.white.opacity(0.7))
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.black.opacity(0.9))
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.playerState {
        case .idle, .loading:
            ProgressView("Loading video…")
                .tint(.white)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .loaded(let player):
            VideoPlayerRepresentable(player: player)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
            ContentUnavailableView(
                "Playback Error",
                systemImage: "exclamationmark.triangle",
                description: Text(message)
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(.white)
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
