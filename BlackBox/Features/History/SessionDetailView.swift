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
            case .loaded:
                detailContent
            case .failed(let message):
                ContentUnavailableView(
                    "Unable to Load Session",
                    systemImage: "exclamationmark.triangle",
                    description: Text(message)
                )
            }
        }
        .navigationTitle("Detail")
        .safeAreaInset(edge: .top) {
            if let thermalWarningState = viewModel.activeThermalWarningState {
                thermalWarningBanner(thermalWarningState)
            }
        }
        .task {
            viewModel.onAppear()
        }
        .alert("Delete this session?", isPresented: $showDeleteConfirmation) {
            Button("Delete", role: .destructive) {
                Task {
                    if await viewModel.deleteSession() {
                        onDelete()
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This will permanently delete the recording and all related telemetry.")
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
    var detailContent: some View {
        ScrollView {
            VStack {
                LazyVGrid(columns: [.init(.flexible()), .init(.flexible())]) {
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
                .padding(.horizontal)

                VStack {
                    Button("Play Video", systemImage: "play.rectangle") {
                        guard case .loaded(let session) = viewModel.session else { return }
                        onPlay(session.id)
                    }
                    .minimumTouchTarget(height: TouchTarget.minimum)
                    .buttonStyle(.borderedProminent)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityLabel("Play session video")

                    Button("Share Session", systemImage: "square.and.arrow.up") {
                        guard let item = viewModel.shareConfirmationItem else { return }
                        onShare(item)
                    }
                    .minimumTouchTarget(height: TouchTarget.minimum)
                    .buttonStyle(.bordered)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityLabel("Share session")

                    Button("Merge Session", systemImage: "square.stack.3d.down.right") {
                        guard case .loaded(let session) = viewModel.session else { return }
                        onMerge(session.id)
                    }
                    .minimumTouchTarget(height: TouchTarget.minimum)
                    .buttonStyle(.bordered)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityLabel("Merge session media")

                    Button("Delete Session", systemImage: "trash") {
                        showDeleteConfirmation = true
                    }
                    .minimumTouchTarget(height: TouchTarget.minimum)
                    .buttonStyle(.bordered)
                    .tint(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .disabled(viewModel.isDeleting)
                    .accessibilityLabel("Delete session")
                }
                .padding(.horizontal)
            }
            .padding(.vertical)
        }
    }

    func thermalWarningBanner(_ warningState: ThermalWarningState) -> some View {
        HStack(alignment: .top) {
            HStack(alignment: .top) {
                Image(systemName: "thermometer.sun.fill")
                    .foregroundStyle(AppTheme.warningColor)
                    .accessibilityHidden(true)

                VStack(alignment: .leading) {
                    Text(warningState.title)
                        .font(.headline)

                    Text(warningState.message)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)

            Spacer()

            Button("Dismiss", systemImage: "xmark") {
                viewModel.dismissThermalWarning()
            }
            .labelStyle(.iconOnly)
            .accessibilityLabel("Dismiss thermal warning")
        }
        .padding()
        .background(AppTheme.warningColor.opacity(0.12))
        .clipShape(.rect(cornerRadius: 12))
        .padding(.horizontal)
    }
}
