import SwiftUI
internal import AVFoundation

struct HomeView: View {
    @State private var viewModel: HomeViewModel
    let settings: AppSettings
    let sessionLibraryRefreshController: SessionLibraryRefreshController
    let onStartRecording: () -> Void
    let onTrackDrive: () -> Void
    let onPlanDrive: () -> Void
    let hasActiveTrackingDrive: Bool
    let onOpenLastSession: (String) -> Void

    init(
        viewModel: HomeViewModel,
        settings: AppSettings,
        sessionLibraryRefreshController: SessionLibraryRefreshController,
        onStartRecording: @escaping () -> Void,
        onTrackDrive: @escaping () -> Void,
        onPlanDrive: @escaping () -> Void,
        hasActiveTrackingDrive: Bool = false,
        onOpenLastSession: @escaping (String) -> Void
    ) {
        _viewModel = State(wrappedValue: viewModel)
        self.settings = settings
        self.sessionLibraryRefreshController = sessionLibraryRefreshController
        self.onStartRecording = onStartRecording
        self.onTrackDrive = onTrackDrive
        self.onPlanDrive = onPlanDrive
        self.hasActiveTrackingDrive = hasActiveTrackingDrive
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

                StartRecordingCard(setupChips: setupChips, onStart: onStartRecording)
                    .disabled(hasActiveTrackingDrive)

                Button(
                    hasActiveTrackingDrive ? "Open GPS-only drive" : "Start GPS-only drive",
                    systemImage: Icon.gps.systemName,
                    action: onTrackDrive
                )
                .buttonStyle(.blackBox(.secondary))

                Button("Plan a drive", systemImage: "map", action: onPlanDrive)
                    .buttonStyle(.blackBox(.secondary))
                    .disabled(hasActiveTrackingDrive)

                if let thermalWarningState = viewModel.activeThermalWarningState {
                    ThermalWarningBanner(
                        warningState: thermalWarningState,
                        addsOuterHorizontalPadding: false,
                        onDismiss: viewModel.dismissThermalWarning
                    )
                }

                switch viewModel.lastSession {
                case .idle, .loading:
                    ProgressView("Loading last drive…")
                        .tint(Palette.inkMuted)
                        .foregroundStyle(Palette.inkMuted)
                        .frame(maxWidth: .infinity, minHeight: 120)
                case .loaded(let session):
                    if let session {
                        LastDriveCard(session: session, settings: settings) {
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

                StorageCard(
                    usedBytes: viewModel.totalStorageUsedBytes,
                    capGB: viewModel.storageCapGB,
                    usageFraction: viewModel.storageUsageFraction,
                    recordingTimeLeft: recordingTimeLeft,
                    isWarning: viewModel.isStorageWarning
                )

                if viewModel.isStorageWarning, let remainingBytes = viewModel.remainingManagedBytes {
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
        .task(id: settings.revision) {
            viewModel.refresh()
        }
        .task(id: sessionLibraryRefreshController.revision) {
            viewModel.refresh()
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
            onStartRecording: {},
            onTrackDrive: {},
            onPlanDrive: {},
            onOpenLastSession: { _ in }
        )
    }
}

private extension HomeView {
    /// The current recording setup, as Home's chips state it.
    var setupChips: [String] {
        [
            DisplayFormatting.qualitySummary(settings.recordingPreset),
            settings.defaultCameraPosition == .front ? "Front camera" : "Rear camera",
            settings.recordAudio ? "Audio on" : "Audio off"
        ]
    }

    /// "About 55 hours of recording left", from the space left under the storage limit.
    var recordingTimeLeft: String? {
        guard let capBytes = viewModel.storageCapBytes else { return nil }
        let remainingBytes = max(0, capBytes - viewModel.totalStorageUsedBytes)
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
