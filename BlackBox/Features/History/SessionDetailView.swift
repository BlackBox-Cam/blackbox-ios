import SwiftUI

struct SessionDetailView: View {
    @State private var viewModel: SessionDetailViewModel
    @State private var showDeleteConfirmation = false
    let onPlay: (_ sessionId: String) -> Void
    let onShare: (ShareConfirmationItem) -> Void
    let onMerge: (_ sessionId: String) -> Void
    let onDelete: () -> Void

    init(
        viewModel: SessionDetailViewModel,
        onPlay: @escaping (_ sessionId: String) -> Void,
        onShare: @escaping (ShareConfirmationItem) -> Void,
        onMerge: @escaping (_ sessionId: String) -> Void,
        onDelete: @escaping () -> Void
    ) {
        _viewModel = State(wrappedValue: viewModel)
        self.onPlay = onPlay
        self.onShare = onShare
        self.onMerge = onMerge
        self.onDelete = onDelete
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
        .navigationBarTitleDisplayMode(.inline)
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
        .alert("Delete this drive?", isPresented: $showDeleteConfirmation) {
            Button("Delete", role: .destructive) {
                Task {
                    if await viewModel.deleteSession() {
                        onDelete()
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This permanently deletes the drive and its recorded data.")
        }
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

    func detailContent(_ session: Session) -> some View {
        ScrollView {
            VStack(spacing: Spacing.s14) {
                DriveReviewHeader(session: session)
                RecordedRouteCard(session: session, viewModel: viewModel.recordedRoute)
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

                if let speedChartData = viewModel.speedChartData {
                    SpeedChartCard(data: speedChartData)
                }
            }
            .padding(.horizontal, Spacing.s20)
            .padding(.top, Spacing.s8)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: Spacing.s10) {
                if viewModel.hasPlayableVideo {
                    Button("Play video", systemImage: Icon.play.systemName) {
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

                        Button("Merge", systemImage: Icon.merge.systemName) {
                            onMerge(session.id)
                        }
                        .buttonStyle(.blackBox(.secondary))
                        .accessibilityLabel("Merge this drive with others")
                    }
                }

                Button("Delete drive", systemImage: Icon.trash.systemName) {
                    showDeleteConfirmation = true
                }
                .buttonStyle(.blackBox(.destructive))
                .disabled(viewModel.isDeleting)
            }
            .padding(.horizontal, Spacing.s20)
            .padding(.top, Spacing.s12)
            .padding(.bottom, Spacing.s8)
            .background(Palette.surface)
        }
    }
}
