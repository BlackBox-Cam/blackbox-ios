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
            ChoiceSegmentedControl(
                accessibilityLabel: "Show",
                options: Filter.allCases,
                selection: $selection
            ) { $0.rawValue }
        }
    }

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
                            details: viewModel.details[session.id],
                            isSelected: selectedSessionIDs.contains(session.id)
                        )
                        .task(id: session.id) {
                            if session.recordingMode == .video {
                                await viewModel.loadThumbnail(for: session.id)
                            }
                            await viewModel.loadDetails(for: session)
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

/// One drive in History: "08:12 · 26 min", a distance line, its kind ("Video", "Trip only"), a note
/// when GPS was short or the drive was planned, and a video's file size. Trips show their route.
private struct HistorySessionRow: View {
    let session: Session
    let settings: AppSettings
    let thumbnail: UIImage?
    let details: SessionHistoryViewModel.Details?
    let isSelected: Bool

    private var isTrip: Bool { session.recordingMode == .noMedia }

    var body: some View {
        HStack(spacing: Spacing.s12) {
            Group {
                if isTrip {
                    RouteThumbnail(route: details?.route, plannedRoute: details?.plan?.route)
                } else {
                    VideoThumbnail(image: thumbnail)
                }
            }
            .frame(width: Metrics.thumbnailWidth, height: 52)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .textStyle(.bodyStrong)
                    .foregroundStyle(Palette.ink)
                Text(subtitle)
                    .textStyle(.caption)
                    .foregroundStyle(Palette.inkMuted)
                HStack(spacing: Spacing.s6) {
                    HistoryTag(text: isTrip ? "Trip only" : "Video", tone: isTrip ? .accent : .neutral)
                    if let note {
                        HistoryTag(text: note.text, tone: note.tone)
                    }
                }
                .padding(.top, 3)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)

            if !isTrip {
                MediaRowValue(text: DisplayFormatting.fileSize(session.totalFileSizeBytes))
            }
        }
        .padding(.vertical, Spacing.s10)
        .padding(.leading, Spacing.s10)
        .padding(.trailing, Spacing.s14)
        .frame(minHeight: 72)
        .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: Radius.lg)
                    .strokeBorder(Palette.accent, lineWidth: 2)
            }
        }
        .contentShape(.rect(cornerRadius: Radius.lg))
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the drive's details")
    }

    private var title: String {
        "\(DisplayFormatting.timeOfDay(session.startTime)) · \(DisplayFormatting.shortDuration(seconds: session.duration()))"
    }

    private var subtitle: String {
        guard session.distanceCoverage != .unavailable else { return "Distance unavailable" }
        let distance = DisplayFormatting.distance(session.totalDistanceMetres)
        if let plan = details?.plan {
            return "\(plan.start.name) → \(plan.end.name) · \(distance)"
        }
        return "\(distance) · avg \(settings.formatSpeed(session.averageSpeedKmh))"
    }

    /// One note at most: GPS problems first, since they explain the figures, then "Planned".
    private var note: (text: String, tone: HistoryTag.Tone)? {
        if session.distanceCoverage == .unavailable { return ("Too few GPS points", .warning) }
        if session.distanceCoverage == .partial || session.traceIncomplete == true { return ("Partial GPS", .warning) }
        if details?.plan != nil { return ("Planned", .neutral) }
        return nil
    }
}

/// A small label on a History row: "Video", "Trip only", "Partial GPS".
private struct HistoryTag: View {
    enum Tone {
        case neutral
        case accent
        case warning
    }

    let text: String
    let tone: Tone

    var body: some View {
        Text(text)
            .textStyle(.tabLabel, weight: .semibold)
            .foregroundStyle(foreground)
            .padding(.vertical, 3)
            .padding(.horizontal, 7)
            .background(background, in: .rect(cornerRadius: Radius.xs))
    }

    private var foreground: Color {
        switch tone {
        case .neutral: Palette.inkMuted
        case .accent: Palette.accent
        case .warning: Palette.warning
        }
    }

    private var background: Color {
        switch tone {
        case .neutral: Palette.surfaceControl
        case .accent: Palette.accentSoft
        case .warning: Palette.warningSoft
        }
    }
}
