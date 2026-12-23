import SwiftUI

struct SessionSummaryView: View {
    @State private var viewModel: SessionSummaryViewModel
    @State private var showDeleteConfirmation = false
    @State private var showsRoute = false

    let onPlay: () -> Void
    let onPlayView: (TripVideoRole) -> Void
    let onSaveClip: ((TripBookmark, TripVideoRole) -> Void)?
    let onBookmark: (Date) -> Void
    let onShare: (ShareConfirmationItem) -> Void
    let onDismiss: () -> Void

    init(
        viewModel: SessionSummaryViewModel,
        onPlay: @escaping () -> Void,
        onPlayView: @escaping (TripVideoRole) -> Void = { _ in },
        onSaveClip: ((TripBookmark, TripVideoRole) -> Void)? = nil,
        onBookmark: @escaping (Date) -> Void = { _ in },
        onShare: @escaping (ShareConfirmationItem) -> Void,
        onDismiss: @escaping () -> Void
    ) {
        _viewModel = State(wrappedValue: viewModel)
        self.onPlay = onPlay
        self.onPlayView = onPlayView
        self.onSaveClip = onSaveClip
        self.onBookmark = onBookmark
        self.onShare = onShare
        self.onDismiss = onDismiss
    }

    var body: some View {
        Group {
            switch viewModel.session {
            case .idle, .loading:
                ProgressView("Loading summary…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .loaded(let session):
                summaryContent(session)
            case .failed(let message):
                ContentUnavailableView(
                    "Couldn't load this drive",
                    systemImage: Icon.warning.systemName,
                    description: Text(message)
                )
            }
        }
        .screenBackground()
        .navigationBarBackButtonHidden()
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .task {
            viewModel.onAppear()
        }
        .task(id: videoSessionID) {
            guard let id = videoSessionID else { return }
            await viewModel.bookmarkReview.load(sessionID: id)
        }
        .task(id: dualSessionID) {
            guard let id = dualSessionID else { return }
            await viewModel.dualOutputs.watch(sessionID: id)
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
                        onDismiss()
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(isTrip ? "This permanently deletes the trip and its route." : "This permanently deletes the drive and its recorded data.")
        }
    }

    /// Phase 1 and Phase 2 merged: the outcome header, then the shared review cards, which end
    /// with the speed chart.
    private func summaryContent(_ session: Session) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.s12) {
                HStack {
                    StatusChip(text: modeChip(session))
                    Spacer()
                    Button("Done", action: onDismiss)
                        .buttonStyle(.blackBox(.pill))
                }

                DriveSavedHeader(
                    title: session.recordingMode == .video ? "Drive saved" : "Trip saved",
                    timeRange: DisplayFormatting.driveTimeRange(start: session.startTime, end: session.endTime)
                )

                if session.usesDualCamera == true {
                    SavedVideosCard(
                        outputs: viewModel.dualOutputs,
                        onPlay: onPlayView,
                        onRetry: { Task { await viewModel.dualOutputs.retry(sessionID: session.id) } }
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
                    onShare: onShare
                )
                if session.recordingMode == .video {
                    TripMomentsCard(
                        review: viewModel.bookmarkReview,
                        onPlay: { onBookmark($0.timestamp) },
                        onSaveClip: onSaveClip.map { save -> (TripBookmark) -> Void in
                            { bookmark in save(bookmark, session.usesDualCamera == true ? .rear : .single) }
                        }
                    )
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

    /// Video: Play video, then Share and Delete. Trip: View route, then Delete trip.
    @ViewBuilder
    private func actions(_ session: Session) -> some View {
        VStack(spacing: Spacing.s10) {
            if session.recordingMode == .video {
                if session.usesDualCamera == true || viewModel.hasPlayableVideo {
                    Button(session.usesDualCamera == true ? "Review drive" : "Play video", systemImage: Icon.play.systemName, action: onPlay)
                        .buttonStyle(.blackBox(.primary))
                        .accessibilityLabel("Play drive video")
                }

                HStack(spacing: Spacing.s10) {
                    if let item = viewModel.shareConfirmationItem {
                        Button("Share", systemImage: Icon.share.systemName) {
                            onShare(item)
                        }
                        .buttonStyle(.blackBox(.secondary))
                        .accessibilityLabel("Share drive")
                    }

                    Button("Delete") {
                        showDeleteConfirmation = true
                    }
                    .buttonStyle(.blackBox(.destructive))
                    .disabled(viewModel.isDeleting)
                    .accessibilityLabel("Delete drive")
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

    private var isTrip: Bool {
        if case .loaded(let session) = viewModel.session { return session.recordingMode == .noMedia }
        return false
    }

    /// "Video drive", "Video · both cameras", "Video · planned trip", "Trip only",
    /// "Trip only · planned trip".
    private func modeChip(_ session: Session) -> String {
        if session.usesDualCamera == true { return "Video · both cameras" }
        let mode = session.recordingMode == .video ? "Video" : "Trip only"
        if viewModel.recordedRoute.plan != nil { return "\(mode) · planned trip" }
        return session.recordingMode == .video ? "Video drive" : "Trip only"
    }

    private var dualSessionID: String? {
        guard case .loaded(let session) = viewModel.session, session.usesDualCamera == true else { return nil }
        return session.id
    }

    private var videoSessionID: String? {
        guard case .loaded(let session) = viewModel.session, session.recordingMode == .video else { return nil }
        return session.id
    }


}

#Preview {
    let database = try! DatabaseManager()

    NavigationStack {
        SessionSummaryView(
            viewModel: SessionSummaryViewModel(
                sessionId: "example",
                database: database,
                storageService: StorageService(database: database),
                appSettings: AppSettings()
            ),
            onPlay: {},
            onShare: { _ in },
            onDismiss: {}
        )
    }
}
