import SwiftUI

struct SessionDetailView: View {
    @State private var viewModel: SessionDetailViewModel
    @State private var showDeleteConfirmation = false
    @State private var showsRoute = false
    @Environment(\.dismiss) private var dismiss
    let onPlay: (_ sessionId: String) -> Void
    let onBookmark: (Date) -> Void
    let onShare: (ShareConfirmationItem) -> Void
    let onMerge: (_ sessionId: String) -> Void
    let onDelete: () -> Void
    let onReuse: ((PlannedTrip) -> Void)?

    init(
        viewModel: SessionDetailViewModel,
        onPlay: @escaping (_ sessionId: String) -> Void,
        onBookmark: @escaping (Date) -> Void = { _ in },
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

    /// "Video · planned trip · 08:12 – 08:38", or "Trip only · 07:42 – 08:08".
    func subtitle(_ session: Session) -> String {
        var parts = [session.recordingMode == .video ? "Video" : "Trip only"]
        if viewModel.recordedRoute.plan != nil { parts.append("planned trip") }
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

                if session.endTime != nil, let plan = viewModel.recordedRoute.plan, let onReuse {
                    Button("Use this route again", systemImage: "arrow.clockwise") { onReuse(plan) }
                        .buttonStyle(.blackBox(.secondary))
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
                    TripIncidentSuggestionList(review: viewModel.bookmarkReview)
                    TripBookmarkList(
                        bookmarks: viewModel.bookmarkReview.bookmarks,
                        onSelect: { onBookmark($0.timestamp) },
                        onDelete: { bookmark in Task { await viewModel.bookmarkReview.delete(bookmark) } }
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

    /// Video: Play video, Share and Merge, then Delete drive. Trip: View route, then Delete trip.
    func actions(_ session: Session) -> some View {
        VStack(spacing: Spacing.s10) {
            if session.recordingMode == .video {
                if session.usesDualCamera == true || viewModel.hasPlayableVideo {
                    Button(session.usesDualCamera == true ? "Review camera views" : "Play video", systemImage: Icon.play.systemName) {
                        onPlay(session.id)
                    }
                    .buttonStyle(.blackBox(.primary))
                    .accessibilityLabel("Play drive video")

                    HStack(spacing: Spacing.s10) {
                        if let item = viewModel.shareConfirmationItem {
                            Button("Share", systemImage: Icon.share.systemName) {
                                onShare(item)
                            }
                            .buttonStyle(.blackBox(.secondary))
                            .accessibilityLabel("Share drive")
                        }

                        if session.usesDualCamera != true {
                            Button("Merge", systemImage: Icon.merge.systemName) {
                                onMerge(session.id)
                            }
                            .buttonStyle(.blackBox(.secondary))
                            .accessibilityLabel("Merge this drive with others")
                        }
                    }
                }

                Button("Delete drive") {
                    showDeleteConfirmation = true
                }
                .buttonStyle(.blackBox(.destructive))
                .disabled(viewModel.isDeleting)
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
}
