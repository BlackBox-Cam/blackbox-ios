import SwiftUI
import UIKit

struct SessionHistoryView: View {
    private enum Filter: String, CaseIterable {
        case all = "All"
        case video = "Video"
        case trip = "Trip only"
    }

    @State private var filter: Filter = .all
    @State private var viewModel: SessionHistoryViewModel
    @State private var selectedSessionIDs: Set<String> = []
    @State private var editMode: EditMode = .inactive

    let settings: AppSettings
    let onOpenSession: (String) -> Void

    init(
        viewModel: SessionHistoryViewModel,
        settings: AppSettings,
        onOpenSession: @escaping (String) -> Void
    ) {
        _viewModel = State(wrappedValue: viewModel)
        self.settings = settings
        self.onOpenSession = onOpenSession
    }

    private struct HistoryModeFilters: View {
        @Binding var selection: Filter

        var body: some View {
            HStack(spacing: Spacing.s8) {
                ForEach(Filter.allCases, id: \.self) { filter in
                    Button(filter.rawValue) { selection = filter }
                        .textStyle(.bodyStrong)
                        .foregroundStyle(selection == filter ? Palette.accent : Palette.inkMuted)
                        .padding(.horizontal, Spacing.s14)
                        .frame(minHeight: 44)
                        .background(selection == filter ? Palette.accentSoft : Palette.surfaceRaised, in: .capsule)
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selection == filter ? .isSelected : [])
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Filter drives")
        }
    }

    var body: some View {
        VStack(spacing: Spacing.s8) {
            ScreenHeader(title: "History", subtitle: viewModel.librarySummary) {
                if canEditSessions {
                    Button(editMode.isEditing ? "Done" : "Select") {
                        withAnimation {
                            editMode = editMode.isEditing ? .inactive : .active
                            selectedSessionIDs.removeAll()
                        }
                    }
                    .buttonStyle(.blackBox(.pill))
                }
            }
            .padding(.horizontal, Spacing.s20)

            if let thermalWarningState = viewModel.activeThermalWarningState {
                ThermalWarningBanner(
                    warningState: thermalWarningState,
                    onDismiss: viewModel.dismissThermalWarning
                )
            }

            switch viewModel.sessions {
            case .idle, .loading:
                ProgressView("Loading drives…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .loaded(let sessions):
                if sessions.isEmpty {
                    ContentUnavailableView(
                        "No drives yet",
                        systemImage: Icon.history.systemName,
                        description: Text("Record your first drive to see it here.")
                    )
                } else {
                    HistoryModeFilters(selection: $filter)
                        .disabled(editMode.isEditing)
                        .padding(.horizontal, Spacing.s20)
                    if filteredDays.isEmpty {
                        ContentUnavailableView("No matching drives", systemImage: Icon.history.systemName)
                    } else {
                        sessionsList
                    }
                }
            case .failed(let message):
                ContentUnavailableView(
                    "Couldn't load your drives",
                    systemImage: Icon.warning.systemName,
                    description: Text(message)
                )
            }
        }
        .padding(.top, Spacing.s8)
        .screenBackground()
        .toolbar(.hidden, for: .navigationBar)
        .environment(\.editMode, $editMode)
        .safeAreaInset(edge: .bottom) {
            if editMode == .active, !selectedSessionIDs.isEmpty {
                Button(deleteSelectionTitle, systemImage: Icon.trash.systemName) {
                    Task {
                        await viewModel.deleteSessions(ids: selectedSessionIDs)
                        selectedSessionIDs.removeAll()
                        editMode = .inactive
                    }
                }
                .buttonStyle(.blackBox(.destructiveFill))
                .padding(.horizontal, Spacing.s20)
                .padding(.vertical, Spacing.s12)
                .background(Palette.surface)
            }
        }
        .task(id: viewModel.libraryRevision) {
            viewModel.loadOrRefresh()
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
                thermalMonitor: ThermalMonitor(),
                thumbnailStore: ThumbnailStore(
                    database: database,
                    storageService: StorageService(database: database)
                )
            ),
            settings: AppSettings(),
            onOpenSession: { _ in }
        )
    }
}

private extension SessionHistoryView {
    var canEditSessions: Bool {
        guard case .loaded(let sessions) = viewModel.sessions else { return false }
        return !sessions.isEmpty
    }

    var deleteSelectionTitle: String {
        let count = selectedSessionIDs.count
        return "Delete \(count.formatted(.number)) \(count == 1 ? "drive" : "drives")"
    }

    var filteredDays: [SessionDayGroup] {
        guard filter != .all, case .loaded(let sessions) = viewModel.sessions else {
            return viewModel.sessionDays
        }
        let mode: TripRecordingMode = filter == .video ? .video : .noMedia
        return SessionDayGroup.grouping(sessions.filter { $0.recordingMode == mode })
    }

    var sessionsList: some View {
        List(selection: $selectedSessionIDs) {
            ForEach(filteredDays) { group in
                Section {
                    ForEach(group.sessions) { session in
                        HistorySessionRow(
                            session: session,
                            settings: settings,
                            thumbnail: viewModel.thumbnail(for: session.id),
                            isSelected: selectedSessionIDs.contains(session.id)
                        )
                        .task(id: session.id) {
                            if session.recordingMode == .video {
                                await viewModel.loadThumbnail(for: session.id)
                            }
                        }
                        .onTapGesture {
                            guard editMode != .active else { return }
                            onOpenSession(session.id)
                        }
                        .accessibilityAddTraits(.isButton)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: Spacing.s4, leading: Spacing.s20, bottom: Spacing.s4, trailing: Spacing.s20))
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            if editMode != .active {
                                Button("Delete", systemImage: Icon.trash.systemName, role: .destructive) {
                                    Task {
                                        await viewModel.deleteSession(id: session.id)
                                    }
                                }
                                .tint(Palette.recordFill)
                            }
                        }
                    }
                } header: {
                    SectionLabel(text: group.label)
                        .listRowInsets(EdgeInsets(top: 0, leading: Spacing.s20, bottom: Spacing.s4, trailing: Spacing.s20))
                }
                .listSectionSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .refreshable {
            viewModel.refresh()
        }
    }
}

/// One drive in History: "08:12 · 42 min", "28.4 km · avg 41 km/h" and its file size.
private struct HistorySessionRow: View {
    let session: Session
    let settings: AppSettings
    let thumbnail: UIImage?
    let isSelected: Bool

    var body: some View {
        MediaRow(
            title: "\(DisplayFormatting.timeOfDay(session.startTime)) · \(DisplayFormatting.shortDuration(seconds: session.duration()))",
            subtitle: "\(DisplayFormatting.distance(for: session)) · avg \(settings.formatSpeed(session.averageSpeedKmh))",
            value: session.recordingMode == .noMedia ? "Trip only" : DisplayFormatting.fileSize(session.totalFileSizeBytes),
            thumbnail: thumbnail,
            isSelected: isSelected
        )
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the drive's details")
    }
}
