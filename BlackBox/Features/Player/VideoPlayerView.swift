import SwiftUI

struct VideoPlayerView: View {
    @State private var viewModel: VideoPlayerViewModel
    @State private var isFullScreen = false
    @State private var isConfirmingDelete = false
    @State private var showsMapAndMoments = false

    let onTrim: (() -> Void)?
    let onTrimCamera: ((TripVideoRole, Date?) -> Void)?
    let onMerge: (() -> Void)?
    let onShare: ((ShareConfirmationItem) -> Void)?
    /// Set when the clip was just merged: confirms it was saved. Its parts are also read
    /// from the clip itself, so they show whenever a merged clip opens.
    let mergeSummary: MergedClipSummary?
    /// Called once the clip has been deleted, to leave the screen. Clips only.
    let onDeleted: (() -> Void)?

    init(
        viewModel: VideoPlayerViewModel,
        onTrim: (() -> Void)? = nil,
        onTrimCamera: ((TripVideoRole, Date?) -> Void)? = nil,
        onMerge: (() -> Void)? = nil,
        onShare: ((ShareConfirmationItem) -> Void)? = nil,
        mergeSummary: MergedClipSummary? = nil,
        onDeleted: (() -> Void)? = nil
    ) {
        _viewModel = State(wrappedValue: viewModel)
        self.onTrim = onTrim
        self.onTrimCamera = onTrimCamera
        self.onMerge = onMerge
        self.onShare = onShare
        self.mergeSummary = mergeSummary
        self.onDeleted = onDeleted
    }

    var body: some View {
        ScrollView {
            playerContent
        }
        .screenBackground()
    }

    private var playerContent: some View {
        VStack(spacing: 18) {
            PlayerHeader(
                title: partsSummary == nil ? viewModel.formattedSessionDate : "Merged clip",
                subtitle: partsSummary == nil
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

            if viewModel.usesDualCamera {
                CameraViewSelection(viewModel: viewModel)
                    .padding(.horizontal, Spacing.s20)
            }

            PlayerFootage(
                playerState: viewModel.playerState,
                stamp: viewModel.footageStamp,
                loadingMessage: viewModel.selectedCameraRole == .combined ? "Preparing Combined…" : "Loading video…",
                onFullScreen: { isFullScreen = true }
            )
            .aspectRatio(16 / 9, contentMode: .fit)
            .frame(maxWidth: .infinity)

            if viewModel.isTripPlayback {
                VStack(alignment: .leading, spacing: Spacing.s8) {
                    HStack {
                        Button("Mark moment", systemImage: "bookmark") { Task { await viewModel.markMoment() } }
                            .frame(minHeight: Metrics.touch)
                            .disabled(viewModel.recordedDate == nil || viewModel.isMarking)
                        Spacer()
                        if let bookmark = viewModel.selectedBookmark, let onTrimCamera {
                            Button("Clip moment", systemImage: "scissors") {
                                onTrimCamera(viewModel.selectedCameraRole ?? .single, bookmark.timestamp)
                            }
                            .frame(minHeight: Metrics.touch)
                            .disabled(!viewModel.canClipBookmark)
                        }
                    }

                    if let notice = viewModel.cameraNotice {
                        Text(notice).font(.caption)
                    }
                    ForEach(viewModel.alternateCameraRoles, id: \.self) { role in
                        Button("Switch to \(role.title)") { viewModel.selectCameraRole(role) }
                            .frame(minHeight: Metrics.touch)
                    }
                    if let message = viewModel.bookmarkMessage { Text(message).font(.caption) }
                    DisclosureGroup("Map & moments", isExpanded: $showsMapAndMoments) {
                        switch viewModel.route {
                        case .idle, .loading: ProgressView("Loading route…")
                        case .loaded(.some(let route)): PlaybackRouteMap(player: viewModel, route: route)
                        case .loaded(.none): Text("No recorded route is available.").font(.caption)
                        case .failed(let message): Text(message).font(.caption)
                        }
                        TripBookmarkList(
                            bookmarks: viewModel.bookmarks, selectedID: viewModel.selectedBookmark?.id,
                            onSelect: viewModel.selectBookmark,
                            onDelete: { bookmark in Task { await viewModel.deleteBookmark(bookmark) } }
                        )
                    }
                }
                .padding(.horizontal, Spacing.s20)
            }

            if case .loaded = viewModel.playerState {
                VStack(spacing: 18) {
                    PlayerScrubber(
                        progress: viewModel.progressFraction,
                        segmentBoundaries: partsSummary == nil ? viewModel.segmentBoundaryFractions : [],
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

                    if let partsSummary {
                        MergedClipPartsCard(summary: partsSummary)
                    }
                }
                .padding(.horizontal, Spacing.s20)
            }

            Spacer(minLength: 0)

            if hasTools {
                HStack {
                    if onTrim != nil || onTrimCamera != nil {
                        PlayerToolButton(title: "Trim", icon: .scissors) {
                            onTrim?()
                            onTrimCamera?(viewModel.selectedCameraRole ?? .single, nil)
                        }
                        .disabled(viewModel.shareConfirmationItem == nil)
                        .accessibilityLabel(viewModel.canDeleteClip ? "Trim this clip" : "Trim this video")
                    }

                    if let onMerge, !viewModel.usesDualCamera {
                        PlayerToolButton(title: "Merge", icon: .merge, action: onMerge)
                            .accessibilityLabel("Merge with other drives")
                    }

                    if let onShare {
                        PlayerToolButton(title: "Share", icon: .share, tone: canDelete ? .accent : .standard) {
                            guard let item = viewModel.shareConfirmationItem else { return }
                            onShare(item)
                        }
                        .accessibilityLabel("Share this video")
                        .disabled(viewModel.shareConfirmationItem == nil)
                    }

                    if canDelete {
                        PlayerToolButton(title: "Delete", icon: .trash, tone: .destructive) {
                            isConfirmingDelete = true
                        }
                        .accessibilityLabel("Delete this clip")
                        .disabled(viewModel.isDeleting)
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
        .alert("Delete this clip?", isPresented: $isConfirmingDelete) {
            Button("Delete", role: .destructive) {
                Task {
                    if await viewModel.deleteClip() {
                        onDeleted?()
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This deletes the clip. The drives it was made from are not affected.")
        }
        .alert("Couldn't delete the clip", isPresented: deleteErrorIsPresented) {
            Button("OK") {
                viewModel.dismissDeleteError()
            }
        } message: {
            Text(viewModel.deleteErrorMessage ?? "")
        }
        .task {
            viewModel.onAppear()
        }
        .task(id: viewModel.usesDualCamera) {
            guard viewModel.usesDualCamera else { return }
            while !Task.isCancelled {
                await viewModel.refreshCombinedCamera()
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
            }
        }
        .onDisappear {
            // Leaving the screen stops playback; opening full screen doesn't.
            if !isFullScreen {
                viewModel.stopWhenLeaving()
            }
        }
    }

    /// The merged clip's parts: from the merge just made, or as saved with the clip.
    private var partsSummary: MergedClipSummary? {
        mergeSummary ?? viewModel.mergeSummary
    }

    /// Each merged part's share of the clip, for the coloured scrubber.
    private var partFractions: [Double] {
        guard let partsSummary, partsSummary.totalDurationSeconds > 0 else { return [] }
        return partsSummary.parts.map { $0.durationSeconds / partsSummary.totalDurationSeconds }
    }

    private var canDelete: Bool {
        onDeleted != nil && viewModel.canDeleteClip
    }

    private var hasTools: Bool {
        onTrim != nil || onTrimCamera != nil || onMerge != nil || onShare != nil || canDelete
    }

    private var deleteErrorIsPresented: Binding<Bool> {
        Binding(
            get: { viewModel.deleteErrorMessage != nil },
            set: { isPresented in
                if !isPresented {
                    viewModel.dismissDeleteError()
                }
            }
        )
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
