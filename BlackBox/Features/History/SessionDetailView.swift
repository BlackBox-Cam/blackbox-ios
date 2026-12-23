import SwiftUI

struct SessionDetailView: View {
    @State private var viewModel: SessionDetailViewModel
    @State private var showDeleteConfirmation = false
    @State private var showsRoute = false
    @State private var videoRole: TripVideoRole = .rear
    @Environment(\.dismiss) private var dismiss
    let onPlay: (_ sessionId: String) -> Void
    let onBookmark: (Date) -> Void
    let onShare: (ShareConfirmationItem) -> Void
    let onMerge: (_ sessionId: String) -> Void
    let onDelete: () -> Void
    let onReuse: ((PlannedTrip) -> Void)?
    let onPlayView: ((TripVideoRole) -> Void)?
    let onSaveClip: ((TripBookmark, TripVideoRole) -> Void)?
    let onPlayFrom: ((Date, TripVideoRole?) -> Void)?

    init(
        viewModel: SessionDetailViewModel,
        onPlay: @escaping (_ sessionId: String) -> Void,
        onPlayView: ((TripVideoRole) -> Void)? = nil,
        onBookmark: @escaping (Date) -> Void = { _ in },
        onSaveClip: ((TripBookmark, TripVideoRole) -> Void)? = nil,
        onPlayFrom: ((Date, TripVideoRole?) -> Void)? = nil,
        onShare: @escaping (ShareConfirmationItem) -> Void,
        onMerge: @escaping (_ sessionId: String) -> Void,
        onDelete: @escaping () -> Void,
        onReuse: ((PlannedTrip) -> Void)? = nil
    ) {
        _viewModel = State(wrappedValue: viewModel)
        self.onPlay = onPlay
        self.onBookmark = onBookmark
        self.onShare = onShare
        self.onMerge = onMerge
        self.onDelete = onDelete
        self.onReuse = onReuse
        self.onPlayView = onPlayView
        self.onSaveClip = onSaveClip
        self.onPlayFrom = onPlayFrom
    }

    var body: some View {
        Group {
            switch viewModel.session {
            case .idle, .loading:
                ProgressView("Loading session…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .loaded(let session):
                detailContent(session)
            case .failed(let message):
                ContentUnavailableView(
                    "Couldn't load this drive",
                    systemImage: Icon.warning.systemName,
                    description: Text(message)
                )
            }
        }
        .screenBackground()
        .navigationTitle(navigationTitle)
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .safeAreaInset(edge: .top) {
            if let thermalWarningState = viewModel.activeThermalWarningState {
                ThermalWarningBanner(
                    warningState: thermalWarningState,
                    onDismiss: viewModel.dismissThermalWarning
                )
                .padding(.bottom, Spacing.s8)
            }
        }
        .task {
            viewModel.onAppear()
        }
        .task(id: videoSessionID) {
            guard let id = videoSessionID else { return }
            await viewModel.bookmarkReview.load(sessionID: id)
            await viewModel.loadThumbnail()
        }
        .alert("Marked moments", isPresented: Binding(
            get: { viewModel.bookmarkReview.error != nil }, set: { if !$0 { viewModel.bookmarkReview.error = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.bookmarkReview.error ?? "")
        }
        .alert(isTrip ? "Delete this trip?" : "Delete this drive?", isPresented: $showDeleteConfirmation) {
            Button("Delete", role: .destructive) {
                Task {
                    if await viewModel.deleteSession() {
                        onDelete()
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(isTrip ? "This permanently deletes the trip and its route." : "This permanently deletes the drive and its recorded data.")
        }
    }

    private var videoSessionID: String? {
        guard case .loaded(let session) = viewModel.session, session.recordingMode == .video else { return nil }
        return session.id
    }


}

#Preview {
    let database = try! DatabaseManager()

    NavigationStack {
        SessionDetailView(
            viewModel: SessionDetailViewModel(
                sessionId: "example",
                database: database,
                storageService: StorageService(database: database),
                sessionLibraryRefreshController: SessionLibraryRefreshController(),
                appSettings: AppSettings(),
                thermalMonitor: ThermalMonitor()
            ),
            onPlay: { _ in },
            onShare: { _ in },
            onMerge: { _ in },
            onDelete: {}
        )
    }
}

private extension SessionDetailView {
    /// "Today, 08:12", naming the drive by its time, never a file name.
    var navigationTitle: String {
        guard case .loaded(let session) = viewModel.session else { return "Drive" }
        return DisplayFormatting.dayAndTime(session.startTime)
    }

    var isTrip: Bool {
        guard case .loaded(let session) = viewModel.session else { return false }
        return session.recordingMode == .noMedia
    }

    /// "Video · both cameras · 08:12 – 08:54", "Video · planned trip · 08:12 – 08:38", or
    /// "Trip only · 07:42 – 08:08".
    func subtitle(_ session: Session) -> String {
        var parts = [session.recordingMode == .video ? "Video" : "Trip only"]
        if session.usesDualCamera == true {
            parts.append("both cameras")
        } else if viewModel.recordedRoute.plan != nil {
            parts.append("planned trip")
        }
        let start = DisplayFormatting.timeOfDay(session.startTime)
        parts.append(session.endTime.map { "\(start) – \(DisplayFormatting.timeOfDay($0))" } ?? start)
        return parts.joined(separator: " · ")
    }

    func header(_ session: Session) -> some View {
        HStack(spacing: Spacing.s10) {
            Button {
                dismiss()
            } label: {
                Image(systemName: Icon.back.systemName)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .frame(width: Metrics.touch, height: Metrics.touch)
                    .background(Palette.surfaceControl, in: .circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back to History")

            VStack(alignment: .leading, spacing: 1) {
                Text(navigationTitle)
                    .font(.custom(FontName.sansBold, size: 22, relativeTo: .title2))
                    .foregroundStyle(Palette.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(subtitle(session))
                    .textStyle(.caption)
                    .foregroundStyle(Palette.inkMuted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    func detailContent(_ session: Session) -> some View {
        ScrollView {
            VStack(spacing: Spacing.s12) {
                header(session)

                if session.recordingMode == .video, canPlay(session) {
                    DriveVideoHero(
                        thumbnail: viewModel.thumbnail,
                        duration: viewModel.formattedDuration,
                        usesDualCamera: session.usesDualCamera == true,
                        role: $videoRole,
                        onPlay: { play(session) }
                    )
                }

                DriveReviewCards(
                    session: session,
                    route: viewModel.recordedRoute,
                    showsRoute: $showsRoute,
                    bookmarks: viewModel.bookmarkReview.bookmarks, onBookmark: { onBookmark($0.timestamp) },
                    distance: viewModel.formattedDistance,
                    duration: viewModel.formattedDuration,
                    averageSpeed: viewModel.formattedAverageSpeed,
                    topSpeed: viewModel.formattedTopSpeed,
                    locationPoints: viewModel.formattedLocationPointCount,
                    fileSize: session.recordingMode == .video ? viewModel.formattedFileSize : nil,
                    speedChartData: viewModel.speedChartData,
                    onShare: onShare,
                    onPlayFromPlace: playFromPlace(session),
                    playViewTitle: session.usesDualCamera == true ? videoRole.title : nil
                )
                if session.recordingMode == .video {
                    TripMomentsCard(
                        review: viewModel.bookmarkReview,
                        onPlay: { onBookmark($0.timestamp) },
                        onSaveClip: onSaveClip.map { save -> (TripBookmark) -> Void in
                            { bookmark in save(bookmark, clipRole(session)) }
                        }
                    )
                }
                if session.endTime != nil, let plan = viewModel.recordedRoute.plan, let onReuse {
                    ReuseRouteRow(plan: plan, mode: session.recordingMode) { onReuse(plan) }
                }
                if session.recordingMode == .noMedia {
                    TripAttachmentReview(
                        sessionID: session.id, store: viewModel.attachmentStore,
                        routeModel: viewModel.recordedRoute, onShare: onShare
                    )
                }
            }
            .padding(.horizontal, Spacing.s20)
            .padding(.top, Spacing.s8)
            .padding(.bottom, Spacing.s16)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            actions(session)
                .padding(.horizontal, Spacing.s20)
                .padding(.top, Spacing.s12)
                .padding(.bottom, Spacing.s8)
                .background(Palette.surface)
        }
    }

    /// Video: Share, Merge (one camera) and Delete drive side by side; the video above plays it.
    /// Trip: View route, then Delete trip.
    func actions(_ session: Session) -> some View {
        VStack(spacing: Spacing.s10) {
            if session.recordingMode == .video {
                HStack(spacing: Spacing.s10) {
                    if let item = viewModel.shareConfirmationItem {
                        Button("Share", systemImage: Icon.share.systemName) {
                            onShare(item)
                        }
                        .buttonStyle(.blackBox(.secondary))
                        .accessibilityLabel("Share drive")
                    }

                    if session.usesDualCamera != true, viewModel.hasPlayableVideo {
                        Button("Merge", systemImage: Icon.merge.systemName) {
                            onMerge(session.id)
                        }
                        .buttonStyle(.blackBox(.secondary))
                        .accessibilityLabel("Merge this drive with others")
                    }

                    Button("Delete drive") {
                        showDeleteConfirmation = true
                    }
                    .buttonStyle(.blackBox(.destructive))
                    .disabled(viewModel.isDeleting)
                }
            } else {
                if case .loaded(.some) = viewModel.recordedRoute.route {
                    Button("View route") { showsRoute = true }
                        .buttonStyle(.blackBox(.primary))
                }

                Button("Delete trip") {
                    showDeleteConfirmation = true
                }
                .buttonStyle(.blackBox(.destructive))
                .disabled(viewModel.isDeleting)
            }
        }
    }

    /// Play from a place on a video drive with footage, on the chosen view.
    func playFromPlace(_ session: Session) -> ((Date) -> Void)? {
        guard session.recordingMode == .video, canPlay(session), let onPlayFrom else { return nil }
        let role: TripVideoRole? = session.usesDualCamera == true ? videoRole : nil
        return { time in onPlayFrom(time, role) }
    }

    func canPlay(_ session: Session) -> Bool {
        session.usesDualCamera == true || viewModel.hasPlayableVideo
    }

    /// Opens the player on the chosen view of a both-cameras drive, or plays the one video.
    func play(_ session: Session) {
        if session.usesDualCamera == true, let onPlayView {
            onPlayView(videoRole)
        } else {
            onPlay(session.id)
        }
    }

    /// A clip is cut from one camera: the chosen one, or Rear when Combined is showing.
    func clipRole(_ session: Session) -> TripVideoRole {
        guard session.usesDualCamera == true else { return .single }
        return videoRole == .front ? .front : .rear
    }
}

/// "Use this route again" with the route under it: "Osu → 2 stops → East Legon · Video".
private struct ReuseRouteRow: View {
    let plan: PlannedTrip
    let mode: TripRecordingMode
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.s12) {
                Image(systemName: Icon.route.systemName)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.accent)
                    .frame(width: 36, height: 36)
                    .background(Palette.accentSoft, in: .rect(cornerRadius: Radius.sm))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Use this route again")
                        .textStyle(.bodyStrong)
                        .foregroundStyle(Palette.ink)
                    Text("\(HomeScheduledTripCard.title(for: plan)) · \(mode == .video ? "Video" : "Trip only")")
                        .textStyle(.label, weight: .medium)
                        .foregroundStyle(Palette.inkMuted)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: Icon.chevronRight.systemName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.inkMuted)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, Spacing.s12)
            .padding(.horizontal, Spacing.s14)
            .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.xl))
            .contentShape(.rect(cornerRadius: Radius.xl))
        }
        .buttonStyle(.plain)
    }
}
