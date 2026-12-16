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
            case .loaded(let session):
                summaryContent(session)
            case .failed(let message):
                ContentUnavailableView(
                    "Could not load session",
                    systemImage: "exclamationmark.triangle",
                    description: Text(message)
                )
            }
        }
        .navigationTitle("Summary")
        .navigationBarBackButtonHidden()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("", systemImage: "xmark") {
                    onDismiss()
                }
                .minimumTouchTarget()
            }
        }
        .task {
            viewModel.onAppear()
        }
        .alert("Delete this session?", isPresented: $showDeleteConfirmation) {
            Button("Delete", role: .destructive) {
                Task {
                    if await viewModel.deleteSession() {
                        onDismiss()
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This will permanently delete the recording and all related telemetry.")
        }
    }

    @ViewBuilder
    private func summaryContent(_ session: Session) -> some View {
        ScrollView {
            VStack(spacing: 24) {
                LazyVGrid(columns: [.init(.flexible()), .init(.flexible())], spacing: 16) {
                    SessionSummaryMetricCard(
                        title: "Duration",
                        value: viewModel.formattedDuration,
                        systemImage: "clock"
                    )
                    SessionSummaryMetricCard(
                        title: "Distance",
                        value: viewModel.formattedDistance,
                        systemImage: "road.lanes"
                    )
                    SessionSummaryMetricCard(
                        title: "Avg Speed",
                        value: viewModel.formattedAverageSpeed,
                        systemImage: "speedometer"
                    )
                    SessionSummaryMetricCard(
                        title: "Top Speed",
                        value: viewModel.formattedTopSpeed,
                        systemImage: "gauge.with.needle.fill"
                    )
                    SessionSummaryMetricCard(
                        title: "GPS Points",
                        value: viewModel.formattedLocationPointCount,
                        systemImage: "location"
                    )
                    SessionSummaryMetricCard(
                        title: "File Size",
                        value: viewModel.formattedFileSize,
                        systemImage: "doc"
                    )
                }
                .padding(.horizontal, 16)

                HStack(spacing: 12) {
                    Button("Play", systemImage: "play.fill") {
                        onPlay()
                    }
                    .frame(maxWidth: .infinity)
                    .minimumTouchTarget(height: TouchTarget.minimum)
                    .buttonStyle(.borderedProminent)
                    .accessibilityLabel("Play session video")

                    Button("Share", systemImage: "square.and.arrow.up") {
                        guard let item = viewModel.shareConfirmationItem else { return }
                        onShare(item)
                    }
                    .frame(maxWidth: .infinity)
                    .minimumTouchTarget(height: TouchTarget.minimum)
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Share session")

                    Button("Delete", systemImage: "trash") {
                        showDeleteConfirmation = true
                    }
                    .frame(maxWidth: .infinity)
                    .minimumTouchTarget(height: TouchTarget.minimum)
                    .buttonStyle(.bordered)
                    .tint(.red)
                    .disabled(viewModel.isDeleting)
                    .accessibilityLabel("Delete session")
                }
                .padding(.horizontal, 16)
            }
            .padding(.vertical, 16)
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
