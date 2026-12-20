import SwiftUI

struct SessionSummaryView: View {
    @State private var viewModel: SessionSummaryViewModel
    @State private var showDeleteConfirmation = false
    @State private var showsRoute = false

    let onPlay: () -> Void
    let onShare: (ShareConfirmationItem) -> Void
    let onDismiss: () -> Void

    init(
        viewModel: SessionSummaryViewModel,
        onPlay: @escaping () -> Void,
        onShare: @escaping (ShareConfirmationItem) -> Void,
        onDismiss: @escaping () -> Void
    ) {
        _viewModel = State(wrappedValue: viewModel)
        self.onPlay = onPlay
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

    /// Phase 1 and Phase 2 merged: the outcome header, then the speed chart, the route, the
    /// distance driven, three figures, notices and recording details.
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

                if let speedChartData = viewModel.speedChartData {
                    SpeedChartCard(data: speedChartData)
                }

                RecordedRouteCard(session: session, viewModel: viewModel.recordedRoute, showsRoute: $showsRoute)

                DrivenDistanceCard(
                    session: session,
                    value: viewModel.formattedDistance,
                    plan: viewModel.recordedRoute.plan
                )

                Grid(horizontalSpacing: Spacing.s10, verticalSpacing: Spacing.s10) {
                    GridRow {
                        SessionSummaryMetricCard(title: "Duration", value: viewModel.formattedDuration, size: .regular)
                        SessionSummaryMetricCard(title: "Average", value: viewModel.formattedAverageSpeed, size: .regular)
                        SessionSummaryMetricCard(title: "Top speed", value: viewModel.formattedTopSpeed, size: .regular)
                    }
                }

                DriveReviewNotices(session: session, plan: viewModel.recordedRoute.plan)

                DisclosureGroup("Recording details") {
                    LabeledContent("Location points", value: viewModel.formattedLocationPointCount)
                    if session.recordingMode == .video {
                        LabeledContent("File size", value: viewModel.formattedFileSize)
                    }
                }
                .textStyle(.body)
                .cardStyle()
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
                if viewModel.hasPlayableVideo {
                    Button("Play video", systemImage: Icon.play.systemName, action: onPlay)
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

    /// "Video drive", "Video · planned trip", "Trip only", "Trip only · planned trip".
    private func modeChip(_ session: Session) -> String {
        let mode = session.recordingMode == .video ? "Video" : "Trip only"
        if viewModel.recordedRoute.plan != nil { return "\(mode) · planned trip" }
        return session.recordingMode == .video ? "Video drive" : "Trip only"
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
