import SwiftUI

struct SessionSummaryView: View {
    @State private var viewModel: SessionSummaryViewModel
    @State private var showDeleteConfirmation = false

    let onPlay: () -> Void
    let onShare: () -> Void
    let onDelete: () -> Void
    let onDismiss: () -> Void

    init(
        viewModel: SessionSummaryViewModel,
        onPlay: @escaping () -> Void,
        onShare: @escaping () -> Void,
        onDelete: @escaping () -> Void,
        onDismiss: @escaping () -> Void
    ) {
        _viewModel = State(wrappedValue: viewModel)
        self.onPlay = onPlay
        self.onShare = onShare
        self.onDelete = onDelete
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
            ToolbarItem(placement: .topBarLeading) {
                Button("Done") {
                    onDismiss()
                }
            }
        }
        .task {
            viewModel.onAppear()
        }
        .alert("Delete this session?", isPresented: $showDeleteConfirmation) {
            Button("Delete", role: .destructive) {
                onDelete()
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
                        value: formattedDuration(start: session.startTime, end: session.endTime),
                        systemImage: "clock"
                    )
                    SessionSummaryMetricCard(
                        title: "Distance",
                        value: formattedDistance(session.totalDistanceMetres),
                        systemImage: "road.lanes"
                    )
                    SessionSummaryMetricCard(
                        title: "Avg Speed",
                        value: "\(formattedWholeNumber(session.averageSpeedKmh)) km/h",
                        systemImage: "speedometer"
                    )
                    SessionSummaryMetricCard(
                        title: "Top Speed",
                        value: "\(formattedWholeNumber(session.topSpeedKmh)) km/h",
                        systemImage: "gauge.with.needle.fill"
                    )
                    SessionSummaryMetricCard(
                        title: "GPS Points",
                        value: viewModel.locationPointCount.formatted(.number),
                        systemImage: "location"
                    )
                    SessionSummaryMetricCard(
                        title: "File Size",
                        value: session.totalFileSizeBytes.formatted(.byteCount(style: .file)),
                        systemImage: "doc"
                    )
                }
                .padding(.horizontal, 16)

                HStack(spacing: 12) {
                    Button("Play", systemImage: "play.fill") {
                        onPlay()
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .buttonStyle(.borderedProminent)
                    .accessibilityLabel("Play session video")

                    Button("Share", systemImage: "square.and.arrow.up") {
                        onShare()
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Share session")

                    Button("Delete", systemImage: "trash") {
                        showDeleteConfirmation = true
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .buttonStyle(.bordered)
                    .tint(.red)
                    .accessibilityLabel("Delete session")
                }
                .padding(.horizontal, 16)
            }
            .padding(.vertical, 16)
        }
    }

    private func formattedDuration(start: Date, end: Date?) -> String {
        let totalSeconds = max(0, Int((end ?? .now).timeIntervalSince(start)))
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        return "\(twoDigits(hours)):\(twoDigits(minutes)):\(twoDigits(seconds))"
    }

    private func formattedDistance(_ metres: Double) -> String {
        if metres >= 1_000 {
            return "\( (metres / 1_000).formatted(.number.precision(.fractionLength(1))) ) km"
        }
        return "\( metres.formatted(.number.precision(.fractionLength(0))) ) m"
    }

    private func formattedWholeNumber(_ value: Double) -> String {
        value.formatted(
            .number
                .precision(.fractionLength(0))
                .rounded(rule: .toNearestOrAwayFromZero)
        )
    }

    private func twoDigits(_ value: Int) -> String {
        value.formatted(.number.precision(.integerLength(2)))
    }
}

#Preview {
    NavigationStack {
        SessionSummaryView(
            viewModel: SessionSummaryViewModel(
                sessionId: "example",
                database: try! DatabaseManager()
            ),
            onPlay: {},
            onShare: {},
            onDelete: {},
            onDismiss: {}
        )
    }
}
