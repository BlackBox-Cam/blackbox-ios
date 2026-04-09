import SwiftUI

struct SessionHistoryView: View {
    @State private var viewModel: SessionHistoryViewModel
    @State private var selectedSessionIDs: Set<String> = []
    @State private var editMode: EditMode = .inactive

    let onOpenSession: (String) -> Void

    init(
        viewModel: SessionHistoryViewModel,
        onOpenSession: @escaping (String) -> Void
    ) {
        _viewModel = State(wrappedValue: viewModel)
        self.onOpenSession = onOpenSession
    }

    var body: some View {
        Group {
            switch viewModel.sessions {
            case .idle, .loading:
                ProgressView("Loading sessions…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .loaded(let sessions):
                if sessions.isEmpty {
                    ContentUnavailableView(
                        "No Sessions Yet",
                        systemImage: "video.slash",
                        description: Text("Record your first drive to see it here.")
                    )
                } else {
                    sessionsList(sessions)
                }
            case .failed(let message):
                ContentUnavailableView(
                    "Unable to Load History",
                    systemImage: "exclamationmark.triangle",
                    description: Text(message)
                )
            }
        }
        .navigationTitle("History")
        .safeAreaInset(edge: .top) {
            if let thermalWarningState = viewModel.activeThermalWarningState {
                thermalWarningBanner(thermalWarningState)
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if canEditSessions {
                    EditButton()
                }
            }
        }
        .environment(\.editMode, $editMode)
        .safeAreaInset(edge: .bottom) {
            if editMode == .active, !selectedSessionIDs.isEmpty {
                Button("Delete \(selectedSessionIDs.count.formatted(.number)) Sessions", systemImage: "trash") {
                    Task {
                        await viewModel.deleteSessions(ids: selectedSessionIDs)
                        selectedSessionIDs.removeAll()
                        editMode = .inactive
                    }
                }
                .minimumTouchTarget()
                .frame(maxWidth: .infinity)
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .padding()
                .background(.bar)
            }
        }
        .task {
            viewModel.onAppear()
        }
    }
}

#Preview {
    let database = try! DatabaseManager()

    NavigationStack {
        SessionHistoryView(
            viewModel: SessionHistoryViewModel(
                database: database,
                storageService: StorageService(database: database),
                sessionLibraryRefreshController: SessionLibraryRefreshController(),
                thermalMonitor: ThermalMonitor()
            ),
            onOpenSession: { _ in }
        )
    }
}

private extension SessionHistoryView {
    var canEditSessions: Bool {
        guard case .loaded(let sessions) = viewModel.sessions else { return false }
        return !sessions.isEmpty
    }

    func sessionsList(_ sessions: [Session]) -> some View {
        List(sessions, selection: $selectedSessionIDs) { session in
            sessionRow(session)
                .contentShape(.rect)
                .onTapGesture {
                    guard editMode != .active else { return }
                    onOpenSession(session.id)
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    if editMode != .active {
                        Button("Delete", systemImage: "trash", role: .destructive) {
                            Task {
                                await viewModel.deleteSession(id: session.id)
                            }
                        }
                    }
                }
        }
        .listStyle(.plain)
    }

    func sessionRow(_ session: Session) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text(session.startTime.formatted(date: .abbreviated, time: .shortened))
                    .font(.headline)

                HStack {
                    Label(formattedDuration(start: session.startTime, end: session.endTime), systemImage: "clock")
                    Label(formattedDistance(session.totalDistanceMetres), systemImage: "road.lanes")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Spacer()

            if editMode != .active {
                Image(systemName: "chevron.right")
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabel(for: session))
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

    func formattedDuration(start: Date, end: Date?) -> String {
        let duration = max(0, (end ?? .now).timeIntervalSince(start))
        if duration >= 3_600 {
            return Duration.seconds(duration).formatted(.time(pattern: .hourMinuteSecond(padHourToLength: 1)))
        }

        return Duration.seconds(duration).formatted(.time(pattern: .minuteSecond(padMinuteToLength: 1)))
    }

    func formattedDistance(_ metres: Double) -> String {
        if metres >= 1_000 {
            return "\((metres / 1_000).formatted(.number.precision(.fractionLength(1)))) km"
        }

        return "\(metres.formatted(.number.precision(.fractionLength(0)))) m"
    }

    func accessibilityLabel(for session: Session) -> String {
        let startedAt = session.startTime.formatted(date: .abbreviated, time: .shortened)
        return "Session from \(startedAt), \(formattedDuration(start: session.startTime, end: session.endTime)), \(formattedDistance(session.totalDistanceMetres))"
    }
}
