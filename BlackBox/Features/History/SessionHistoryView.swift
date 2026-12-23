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
    let onSavedRoutes: () -> Void

    init(
        viewModel: SessionHistoryViewModel,
        settings: AppSettings,
        onOpenSession: @escaping (String) -> Void,
        onSavedRoutes: @escaping () -> Void = {}
    ) {
        _viewModel = State(wrappedValue: viewModel)
        self.settings = settings
        self.onOpenSession = onOpenSession
        self.onSavedRoutes = onSavedRoutes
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
        VStack(spacing: Spacing.s8) {
            ScreenHeader(title: "History", subtitle: viewModel.librarySummary) {
                HStack(spacing: Spacing.s8) {
                    if !editMode.isEditing {
                        Button(action: onSavedRoutes) {
                            Label("Saved routes", systemImage: Icon.route.systemName)
                                .labelStyle(PillLabelStyle())
                        }
                        .buttonStyle(.blackBox(.pill))
                    }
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
                        .overlay(alignment: .topLeading) {
                            if session.usesDualCamera == true {
                                // The cabin inset of a both-cameras drive.
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(Palette.camera)
                                    .overlay {
                                        Image(systemName: "person.fill")
                                            .font(.system(size: 8))
                                            .foregroundStyle(Palette.onFootage.opacity(0.8))
                                    }
                                    .frame(width: 26, height: 16)
                                    .overlay { RoundedRectangle(cornerRadius: 3).strokeBorder(.white, lineWidth: 1) }
                                    .padding(Spacing.s4)
                            }
                        }
                }
            }
            .frame(width: Metrics.thumbnailWidth, height: 54)
            .clipShape(.rect(cornerRadius: Radius.sm))

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.custom(FontName.numericSemiBold, size: 16, relativeTo: .callout).monospacedDigit())
                    .foregroundStyle(Palette.ink)
                Text(subtitle)
                    .textStyle(.label, weight: .medium)
                    .foregroundStyle(Palette.inkMuted)
                    .truncationMode(.tail)
                FlowChips(chips: chips)
                    .padding(.top, Spacing.s4)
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
        .frame(minHeight: 74)
        .background(Palette.surfaceRaised, in: .rect(cornerRadius: 18))
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: 18)
                    .strokeBorder(Palette.accent, lineWidth: 2)
            }
        }
        .contentShape(.rect(cornerRadius: 18))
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
            return "\(HomeScheduledTripCard.title(for: plan)) · \(distance)"
        }
        return "\(distance) · avg \(settings.formatSpeed(session.averageSpeedKmh))"
    }

    /// What the drive holds, as the design's chips: its views or kind, moments and suggestions
    /// for video, captures for a trip, then a GPS problem or "Planned".
    private var chips: [FlowChips.Chip] {
        var chips: [FlowChips.Chip] = []
        if isTrip {
            chips.append(.init(text: "Trip only", tone: .positive))
            if let captures = details?.captures, captures > 0 {
                chips.append(.init(text: captures == 1 ? "1 capture" : "\(captures) captures", icon: .camera))
            }
        } else if session.usesDualCamera == true {
            let views = details?.savedViews ?? 3
            chips.append(.init(text: views >= 3 ? "3 views" : "\(views) of 3 views", icon: .views))
        } else {
            chips.append(.init(text: "Video"))
        }
        if let moments = details?.moments, moments > 0 {
            chips.append(.init(text: moments == 1 ? "1 moment" : "\(moments) moments", icon: .moment))
        }
        if let suggestions = details?.suggestions, suggestions > 0 {
            chips.append(.init(text: "\(suggestions) suggested", tone: .warning))
        }
        if details?.combinedUnfinished == true {
            chips.append(.init(text: "Combined not finished", tone: .warning))
        }
        if session.distanceCoverage == .unavailable {
            chips.append(.init(text: "Too few GPS points", tone: .warning))
        } else if session.distanceCoverage == .partial || session.traceIncomplete == true {
            chips.append(.init(text: "Partial GPS", tone: .warning))
        } else if details?.plan != nil {
            chips.append(.init(text: "Planned"))
        }
        return chips
    }
}

/// A row of `InfoChip`s that wraps onto a second line when it runs out of width.
private struct FlowChips: View {
    struct Chip: Hashable {
        let text: String
        var icon: Icon?
        var tone: StatusChip.Tone = .neutral
    }

    let chips: [Chip]

    var body: some View {
        WrappingRow(spacing: 5) {
            ForEach(chips, id: \.self) { chip in
                InfoChip(text: chip.text, icon: chip.icon, tone: chip.tone)
            }
        }
    }
}

/// Lays children left to right and starts a new line when the next one doesn't fit.
private struct WrappingRow: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, lineHeight: CGFloat = 0, maxX: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += lineHeight + spacing
                lineHeight = 0
            }
            x += size.width + spacing
            maxX = max(maxX, x - spacing)
            lineHeight = max(lineHeight, size.height)
        }
        return CGSize(width: min(maxX, width), height: y + lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, lineHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += lineHeight + spacing
                lineHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
    }
}

/// Icon and title 6pt apart inside a pill button ("Saved routes").
private struct PillLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Spacing.s6) {
            configuration.icon
                .font(.system(size: 13, weight: .semibold))
            configuration.title
        }
    }
}
