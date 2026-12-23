import SwiftUI
internal import AVFoundation

struct HomeView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var viewModel: HomeViewModel
    @State private var mode: TripRecordingMode = .video
    @State private var camera: VideoCameraChoice?
    @State private var cancelsSchedule: TripSchedule?
    let settings: AppSettings
    let sessionLibraryRefreshController: SessionLibraryRefreshController
    let onStartRecording: (Bool) -> Void
    let onTrackDrive: () -> Void
    let onPlanDrive: () -> Void
    let tracking: TrackingTripController?
    let planner: PlannedTripViewModel?
    let onStartPlan: (PlannedTrip) -> Void
    let onEditPlan: (PlannedTrip) -> Void
    let onEditSchedule: (TripSchedule) -> Void
    let onOpenLastSession: (String) -> Void

    init(
        viewModel: HomeViewModel,
        settings: AppSettings,
        sessionLibraryRefreshController: SessionLibraryRefreshController,
        onStartRecording: @escaping (Bool) -> Void,
        onTrackDrive: @escaping () -> Void,
        onPlanDrive: @escaping () -> Void,
        tracking: TrackingTripController? = nil,
        planner: PlannedTripViewModel? = nil,
        onStartPlan: @escaping (PlannedTrip) -> Void = { _ in },
        onEditPlan: @escaping (PlannedTrip) -> Void = { _ in },
        onEditSchedule: @escaping (TripSchedule) -> Void = { _ in },
        onOpenLastSession: @escaping (String) -> Void
    ) {
        _viewModel = State(wrappedValue: viewModel)
        self.settings = settings
        self.sessionLibraryRefreshController = sessionLibraryRefreshController
        self.onStartRecording = onStartRecording
        self.onTrackDrive = onTrackDrive
        self.onPlanDrive = onPlanDrive
        self.tracking = tracking
        self.planner = planner
        self.onStartPlan = onStartPlan
        self.onEditPlan = onEditPlan
        self.onEditSchedule = onEditSchedule
        self.onOpenLastSession = onOpenLastSession
    }

    var body: some View {
        ScrollView {
            VStack(spacing: Spacing.s14) {
                ScreenHeader(
                    title: "BlackBox",
                    eyebrow: Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide))
                ) {
                    GPSStatusChip(status: viewModel.gpsStatus)
                }

                if viewModel.recordingCapacity?.hasRecordingSpace == false {
                    NoticeBanner(
                        icon: .storage,
                        title: "Recording unavailable",
                        message: RecordingStorageCapacity.unavailableMessage,
                        tone: .critical
                    )
                }

                if let tracking, tracking.ownsDrive {
                    HomeRunningTripCard(tracking: tracking, onOpen: onTrackDrive)
                } else {
                    StartRecordingCard(mode: $mode, camera: cameraChoice) {
                        if mode == .video { startVideo() }
                        else { onTrackDrive() }
                    }
                        .disabled(viewModel.recordingCapacity?.hasRecordingSpace == false)

                    if let planner, case .armed(let plan) = planner.state {
                        HomeArmedTripCard(
                            plan: plan,
                            isSaving: planner.isSaving,
                            onStart: { onStartPlan(plan) },
                            onEdit: { onEditPlan(plan) },
                            onCancel: { Task { await planner.disarm(plan) } }
                        )
                    }

                    if let planner, !upcomingSchedules.isEmpty {
                        TimelineView(.periodic(from: .now, by: 15)) { context in
                            VStack(spacing: Spacing.s12) {
                                ForEach(upcomingSchedules, id: \.id) { schedule in
                                    HomeScheduledTripCard(
                                        schedule: schedule,
                                        now: context.date,
                                        canStart: planner.canStartScheduledTrip && !planner.isSaving,
                                        onStart: { onStartPlan(schedule.plan) },
                                        onEdit: { onEditSchedule(schedule) },
                                        onCancel: { cancelsSchedule = schedule }
                                    )
                                }
                            }
                        }
                    }

                    HomePlanLink(isAnother: hasArmedPlan || !upcomingSchedules.isEmpty, onOpen: onPlanDrive)

                    if let message = planner?.message {
                        Text(message)
                            .textStyle(.caption)
                            .foregroundStyle(Palette.inkMuted)
                    }
                }

                if let thermalWarningState = viewModel.activeThermalWarningState {
                    ThermalWarningBanner(
                        warningState: thermalWarningState,
                        addsOuterHorizontalPadding: false,
                        onDismiss: viewModel.dismissThermalWarning
                    )
                }

                // A scheduled trip takes the last drive's place, as the design shows.
                if nextSchedule == nil || tracking?.ownsDrive == true {
                    switch viewModel.lastSession {
                    case .idle, .loading:
                        ProgressView("Loading last drive…")
                            .tint(Palette.inkMuted)
                            .foregroundStyle(Palette.inkMuted)
                            .frame(maxWidth: .infinity, minHeight: 120)
                    case .loaded(let session):
                        if let session {
                            LastDriveCard(session: session, route: viewModel.lastRoute, settings: settings) {
                                onOpenLastSession(session.id)
                            }
                        } else {
                            HomeMessageCard(
                                title: "No drives yet",
                                message: "Your most recent drive will appear here after you finish recording."
                            )
                        }
                    case .failed(let message):
                        HomeMessageCard(title: "Couldn't load your last drive", message: message)
                    }
                }

                StorageCard(
                    usedBytes: viewModel.totalStorageUsedBytes,
                    capGB: viewModel.storageCapGB,
                    usageFraction: viewModel.storageUsageFraction,
                    recordingTimeLeft: recordingTimeLeft,
                    isWarning: viewModel.isStorageWarning
                )

                if viewModel.recordingCapacity?.hasRecordingSpace != false,
                   viewModel.isStorageWarning, let remainingBytes = viewModel.remainingManagedBytes {
                    NoticeBanner(
                        icon: .storage,
                        title: "Storage almost full",
                        message: "\(DisplayFormatting.fileSize(remainingBytes)) left · \(DisplayFormatting.recordingTimeLeft(bytes: remainingBytes, preset: settings.recordingPreset))"
                    )
                }
            }
            .padding(.horizontal, Spacing.s20)
            .padding(.bottom, Spacing.s16)
        }
        .screenBackground()
        .toolbar(.hidden, for: .navigationBar)
        .task {
            viewModel.onAppear()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { viewModel.refresh() }
        }
        .task(id: settings.revision) {
            viewModel.refresh()
        }
        .task(id: sessionLibraryRefreshController.revision) {
            viewModel.refresh()
        }
        .task(id: planner == nil) {
            // Schedules change state on their own (due, missed, started), so keep them current.
            guard let planner else { return }
            while !Task.isCancelled {
                await planner.loadSchedules()
                do { try await Task.sleep(for: .seconds(15)) } catch { return }
            }
        }
        .confirmationDialog("Cancel this scheduled trip?", isPresented: Binding(
            get: { cancelsSchedule != nil },
            set: { if !$0 { cancelsSchedule = nil } }
        ), titleVisibility: .visible, presenting: cancelsSchedule) { schedule in
            Button("Cancel scheduled trip", role: .destructive) {
                Task { await planner?.cancelSchedule(schedule) }
            }
            Button("Keep it", role: .cancel) {}
        } message: { _ in
            Text("It won’t start by itself and its reminder is removed.")
        }
    }
}

#Preview {
    let database = try! DatabaseManager()

    NavigationStack {
        HomeView(
            viewModel: HomeViewModel(
                database: database,
                storageService: StorageService(database: database),
                thermalMonitor: ThermalMonitor(),
                locationService: LocationService()
            ),
            settings: AppSettings(),
            sessionLibraryRefreshController: SessionLibraryRefreshController(),
            onStartRecording: { _ in },
            onTrackDrive: {},
            onPlanDrive: {},
            onOpenLastSession: { _ in }
        )
    }
}

private extension HomeView {
    /// Rear or Front follow the saved "Start with camera"; Both is this screen's own choice and
    /// falls back to Rear on iPhones that can't record both.
    var cameraChoice: Binding<VideoCameraChoice> {
        Binding(
            get: {
                if let camera, camera != .both || DualCameraDevices.isSupported { return camera }
                return settings.defaultCameraPosition == .front ? .front : .rear
            },
            set: { choice in
                camera = choice
                switch choice {
                case .rear: settings.setDefaultCamera(.back)
                case .front: settings.setDefaultCamera(.front)
                case .both: break
                }
            }
        )
    }

    func startVideo() {
        let choice = cameraChoice.wrappedValue
        if choice != .both {
            settings.setDefaultCamera(choice == .front ? .front : .back)
        }
        onStartRecording(choice == .both)
    }

    var hasArmedPlan: Bool {
        guard let planner, case .armed = planner.state else { return false }
        return true
    }

    /// Every schedule that hasn't started yet, earliest first; same-time trips in the order
    /// they were confirmed.
    var upcomingSchedules: [TripSchedule] {
        (planner?.schedules ?? [])
            .filter { $0.status != .started }
            .sorted { ($0.scheduledAt, $0.confirmationOrder) < ($1.scheduledAt, $1.confirmationOrder) }
    }

    /// The earliest schedule that hasn't started yet.
    var nextSchedule: TripSchedule? { upcomingSchedules.first }

    /// "About 55 hours of recording left", from the space left under the storage limit.
    var recordingTimeLeft: String? {
        guard let capacity = viewModel.recordingCapacity else { return nil }
        let remainingBytes = capacity.remainingBytes(
            capGB: viewModel.storageCapGB ?? 0, usedBytes: viewModel.totalStorageUsedBytes
        )
        return DisplayFormatting.recordingTimeLeft(bytes: remainingBytes, preset: settings.recordingPreset)
    }
}

/// Empty and error states on Home, in the place the last-drive card would take.
private struct HomeMessageCard: View {
    let title: String
    let message: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .textStyle(.bodyStrong)
                .foregroundStyle(Palette.ink)

            Text(message)
                .textStyle(.caption)
                .foregroundStyle(Palette.inkMuted)
        }
        .cardStyle()
        .accessibilityElement(children: .combine)
    }
}
