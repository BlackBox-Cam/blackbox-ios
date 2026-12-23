import SwiftUI

struct VideoPlayerView: View {
    @State private var viewModel: VideoPlayerViewModel
    @State private var isFullScreen = false
    @State private var isConfirmingDelete = false
    @State private var showsPlayFromPlace = false

    let onTrim: (() -> Void)?
    let onTrimCamera: ((TripVideoRole, Date?) -> Void)?
    let onMerge: (() -> Void)?
    let onShare: ((ShareConfirmationItem) -> Void)?
    /// Set when the clip was just merged: confirms it was saved. Its parts are also read
    /// from the clip itself, so they show whenever a merged clip opens.
    let mergeSummary: MergedClipSummary?
    /// Set when the clip was just kept from a moment: says it was saved.
    let justSaved: Bool
    /// Called once the clip has been deleted, to leave the screen. Clips only.
    let onDeleted: (() -> Void)?

    init(
        viewModel: VideoPlayerViewModel,
        onTrim: (() -> Void)? = nil,
        onTrimCamera: ((TripVideoRole, Date?) -> Void)? = nil,
        onMerge: (() -> Void)? = nil,
        onShare: ((ShareConfirmationItem) -> Void)? = nil,
        mergeSummary: MergedClipSummary? = nil,
        justSaved: Bool = false,
        onDeleted: (() -> Void)? = nil
    ) {
        _viewModel = State(wrappedValue: viewModel)
        self.onTrim = onTrim
        self.onTrimCamera = onTrimCamera
        self.onMerge = onMerge
        self.onShare = onShare
        self.mergeSummary = mergeSummary
        self.justSaved = justSaved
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
                    ? (viewModel.clipSubtitle ?? viewModel.formattedSubtitle)
                    : "\(viewModel.formattedSessionDate) · \(viewModel.formattedSubtitle)"
            )
            .padding(.horizontal, Spacing.s20)

            if mergeSummary != nil || justSaved {
                Label(savedBannerText, systemImage: Icon.check.systemName)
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
                loadingMessage: viewModel.selectedCameraRole == .combined ? "Preparing Combined…" : "Loading video…",
                onFullScreen: { isFullScreen = true }
            )
            .aspectRatio(16 / 9, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .overlay {
                if viewModel.usesDualCamera, viewModel.isMissingFootageHere {
                    MissingFootageNotice(
                        role: viewModel.selectedCameraRole ?? .rear,
                        alternative: viewModel.alternateCameraRoles.first,
                        onSwitch: viewModel.selectCameraRole
                    )
                }
            }

            if viewModel.usesDualCamera {
                CameraViewSelection(viewModel: viewModel)
                    .padding(.horizontal, Spacing.s20)
            }

            if let notice = tripNotice {
                Text(notice)
                    .textStyle(.label)
                    .foregroundStyle(Palette.inkMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Spacing.s20)
            }

            if case .loaded = viewModel.playerState {
                VStack(spacing: Spacing.s12) {
                    PlayerScrubber(
                        progress: viewModel.progressFraction,
                        segmentBoundaries: partsSummary == nil ? viewModel.segmentBoundaryFractions : [],
                        partFractions: partFractions,
                        moments: viewModel.momentMarks,
                        onMoment: { mark in viewModel.play(fromRecordedTime: mark.id) },
                        gapFractions: viewModel.cameraGapFractions,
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
                        onSkipForward: { viewModel.skip(by: VideoPlayerViewModel.skipInterval) },
                        mark: markControl
                    )

                    if viewModel.isTripPlayback {
                        if case .loaded(.some(let route)) = viewModel.route {
                            PlaybackRouteMap(player: viewModel, route: route) {
                                viewModel.pause()
                                showsPlayFromPlace = true
                            }
                        }
                    } else if let reading = viewModel.currentReading {
                        PlayerLiveStats(
                            reading: reading,
                            unitLabel: viewModel.speedUnitLabel,
                            formatSpeed: viewModel.formattedSpeedValue
                        )
                    }

                    if let partsSummary {
                        MergedClipPartsCard(summary: partsSummary)
                    }

                    if canDelete {
                        KeptClipCard(viewModel: viewModel)
                    }
                }
                .padding(.horizontal, Spacing.s20)
            }

            Spacer(minLength: 0)

            if hasTools {
                HStack(spacing: Spacing.s10) {
                    if let onTrimCamera, viewModel.isTripPlayback {
                        PlayerToolButton(title: "Trim", icon: .scissors) {
                            onTrimCamera(clipRole, nil)
                        }
                        .disabled(viewModel.shareConfirmationItem == nil)
                        .accessibilityLabel("Trim this video")

                        PlayerToolButton(title: "Keep a clip", icon: .moment) {
                            onTrimCamera(clipRole, viewModel.recordedDate)
                        }
                        .disabled(viewModel.recordedDate == nil)
                        .accessibilityLabel("Keep a clip around this moment")
                    } else if onTrim != nil || onTrimCamera != nil {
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
        .fullScreenCover(isPresented: $showsPlayFromPlace) {
            if case .loaded(.some(let route)) = viewModel.route, case .loaded(let session) = viewModel.session {
                PlayFromPlaceScreen(
                    route: route,
                    bookmarks: viewModel.bookmarks,
                    driveStart: session.startTime,
                    viewTitle: viewModel.usesDualCamera ? (viewModel.selectedCameraRole ?? .rear).title : nil,
                    initialTime: viewModel.recordedDate,
                    formatSpeed: formattedSpeed,
                    onPlay: { time in
                        showsPlayFromPlace = false
                        viewModel.play(fromRecordedTime: time)
                    },
                    onClose: { showsPlayFromPlace = false }
                )
            }
        }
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

    private var savedBannerText: String {
        if mergeSummary != nil { return "Merged and saved to Clips" }
        return viewModel.isKept ? "Saved to Clips and kept" : "Saved to Clips"
    }

    /// Mark at the end of the transport row, on a drive only.
    private var markControl: PlayerTransportControls.Mark? {
        guard viewModel.isTripPlayback else { return nil }
        return PlayerTransportControls.Mark(
            isMarked: viewModel.isAtMarkedMoment,
            isEnabled: viewModel.recordedDate != nil && !viewModel.isMarking && !viewModel.isAtMarkedMoment,
            action: { Task { await viewModel.markMoment() } }
        )
    }

    private func formattedSpeed(_ speed: Double?) -> String {
        guard let speed else { return "—" }
        return "\(viewModel.formattedSpeedValue(speed)) \(viewModel.speedUnitLabel)"
    }

    /// Trim and Keep a clip start on the view showing.
    private var clipRole: TripVideoRole {
        guard viewModel.usesDualCamera else { return .single }
        return viewModel.selectedCameraRole ?? .rear
    }

    /// A note under the video that isn't shown on the footage itself: a failed mark, or no GPS
    /// where the map was tapped.
    private var tripNotice: String? {
        if let message = viewModel.bookmarkMessage, message != "Moment marked" { return message }
        if let notice = viewModel.cameraNotice, !(viewModel.usesDualCamera && viewModel.isMissingFootageHere) { return notice }
        return nil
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

/// Over the footage when this view has nothing at the chosen moment: "No front camera footage
/// here", why, and a button to watch a view that has it.
private struct MissingFootageNotice: View {
    let role: TripVideoRole
    let alternative: TripVideoRole?
    let onSwitch: (TripVideoRole) -> Void

    var body: some View {
        VStack(spacing: Spacing.s8) {
            Image(systemName: Icon.warning.systemName)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Palette.warning)
                .frame(width: 40, height: 40)
                .background(Palette.warningSoft, in: .circle)
                .accessibilityHidden(true)
            Text(title)
                .textStyle(.bodyStrong, weight: .bold)
            Text(detail)
                .textStyle(.caption)
                .foregroundStyle(Palette.onFootage.opacity(0.75))
            if let alternative {
                Button("Watch \(alternative.title)") { onSwitch(alternative) }
                    .textStyle(.body, weight: .bold)
                    .foregroundStyle(Palette.onAccent)
                    .padding(.horizontal, Spacing.s16)
                    .frame(height: 40)
                    .background(Palette.accent, in: .capsule)
                    .buttonStyle(.plain)
                    .frame(minHeight: Metrics.touch)
                    .padding(.top, Spacing.s4)
            }
        }
        .foregroundStyle(Palette.onFootage)
        .multilineTextAlignment(.center)
        .padding(.horizontal, 40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.camera)
        .accessibilityElement(children: .contain)
    }

    private var title: String {
        switch role {
        case .front: "No front camera footage here"
        case .rear: "No rear camera footage here"
        default: "No footage here"
        }
    }

    private var detail: String {
        switch role {
        case .front: "The front camera stopped at this moment."
        case .rear: "The rear camera stopped at this moment."
        default: "This view has nothing recorded at this moment."
        }
    }
}

/// Under a clip: "Kept" with a switch, and the drive it came from, which it outlives.
private struct KeptClipCard: View {
    let viewModel: VideoPlayerViewModel

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Spacing.s12) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.accent)
                    .frame(width: 36, height: 36)
                    .background(Palette.accentSoft, in: .rect(cornerRadius: Radius.sm))
                    .accessibilityHidden(true)
                Toggle(isOn: Binding(
                    get: { viewModel.isKept },
                    set: { kept in Task { await viewModel.setKept(kept) } }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Kept")
                            .textStyle(.bodyStrong)
                            .foregroundStyle(Palette.ink)
                        Text(viewModel.keptError ?? (viewModel.isKept
                             ? "Automatic cleanup skips this clip. Turn this off and it follows your cleanup settings."
                             : "Automatic cleanup can delete this clip when space runs low."))
                            .textStyle(.label)
                            .foregroundStyle(viewModel.keptError == nil ? Palette.inkMuted : Palette.warning)
                            .lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .tint(Palette.accent)
                .disabled(viewModel.isUpdatingKept)
            }
            .padding(.vertical, Spacing.s12)
            .padding(.horizontal, Spacing.s16)

            if viewModel.hasSingleSourceDrive {
                Divider().overlay(Palette.line)
                HStack(spacing: Spacing.s12) {
                    Image(systemName: Icon.history.systemName)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Palette.inkMuted)
                        .frame(width: 36, height: 36)
                        .background(Palette.surfaceControl, in: .rect(cornerRadius: Radius.sm))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(viewModel.sourceDriveTitle.map { "From \($0) drive" } ?? "From a deleted drive")
                            .textStyle(.body, weight: .semibold)
                            .foregroundStyle(Palette.ink)
                        Text(viewModel.sourceDriveTitle == nil
                             ? "The clip stayed when the drive was deleted."
                             : "Stays here even if you delete that drive.")
                            .textStyle(.label)
                            .foregroundStyle(Palette.inkMuted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, Spacing.s12)
                .padding(.horizontal, Spacing.s16)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.vertical, Spacing.s4)
        .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.xl))
    }
}
