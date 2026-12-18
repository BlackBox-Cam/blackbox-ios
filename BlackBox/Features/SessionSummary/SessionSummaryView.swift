import SwiftUI

struct SessionSummaryView: View {
    @State private var viewModel: SessionSummaryViewModel
    @State private var showDeleteConfirmation = false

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
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Done", action: onDismiss)
                    .buttonStyle(.blackBox(.pill))
            }
        }
        .task {
            viewModel.onAppear()
        }
        .alert("Delete this drive?", isPresented: $showDeleteConfirmation) {
            Button("Delete", role: .destructive) {
                Task {
                    if await viewModel.deleteSession() {
                        onDismiss()
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This permanently deletes the drive and its recorded data.")
        }
    }

    private func summaryContent(_ session: Session) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.s14) {
                DriveSavedHeader(
                    timeRange: DisplayFormatting.driveTimeRange(start: session.startTime, end: session.endTime)
                )

                if let speedChartData = viewModel.speedChartData {
                    SpeedChartCard(data: speedChartData)
                }

                Grid(horizontalSpacing: Spacing.s10, verticalSpacing: Spacing.s10) {
                    GridRow {
                        SessionSummaryMetricCard(title: "Duration", value: viewModel.formattedDuration)
                        SessionSummaryMetricCard(title: "Distance", value: viewModel.formattedDistance)
                    }
                    GridRow {
                        SessionSummaryMetricCard(title: "Average speed", value: viewModel.formattedAverageSpeed)
                        SessionSummaryMetricCard(title: "Top speed", value: viewModel.formattedTopSpeed)
                    }
                    GridRow {
                        SessionSummaryMetricCard(title: "Location points", value: viewModel.formattedLocationPointCount)
                        if session.recordingMode == .noMedia {
                            SessionSummaryMetricCard(title: "Recording mode", value: "GPS only")
                        } else {
                            SessionSummaryMetricCard(title: "File size", value: viewModel.formattedFileSize)
                        }
                    }
                }

                if session.videoOverlayIncomplete == true {
                    Text("Some video frames were saved without the recording overlay.")
                        .font(.caption)
                        .foregroundStyle(Palette.inkMuted)
                }

                RecordedRouteCard(session: session, viewModel: viewModel.recordedRoute)
            }
            .padding(.horizontal, Spacing.s20)
            .padding(.top, Spacing.s8)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: Spacing.s10) {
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

                    Button("Delete", systemImage: Icon.trash.systemName) {
                        showDeleteConfirmation = true
                    }
                    .buttonStyle(.blackBox(.destructive))
                    .disabled(viewModel.isDeleting)
                    .accessibilityLabel("Delete drive")
                }
            }
            .padding(.horizontal, Spacing.s20)
            .padding(.top, Spacing.s12)
            .padding(.bottom, Spacing.s8)
            .background(Palette.surface)
        }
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
