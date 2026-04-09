import SwiftUI

struct HomeView: View {
    @State private var viewModel: HomeViewModel
    let settings: AppSettings
    let sessionLibraryRefreshController: SessionLibraryRefreshController
    let onStartRecording: () -> Void
    let onOpenLastSession: (String) -> Void

    init(
        viewModel: HomeViewModel,
        settings: AppSettings,
        sessionLibraryRefreshController: SessionLibraryRefreshController,
        onStartRecording: @escaping () -> Void,
        onOpenLastSession: @escaping (String) -> Void
    ) {
        _viewModel = State(wrappedValue: viewModel)
        self.settings = settings
        self.sessionLibraryRefreshController = sessionLibraryRefreshController
        self.onStartRecording = onStartRecording
        self.onOpenLastSession = onOpenLastSession
    }

    var body: some View {
        ScrollView {
            VStack {
                startRecordingButton

                if let thermalWarningState = viewModel.activeThermalWarningState {
                    thermalWarningBanner(thermalWarningState)
                }

                switch viewModel.lastSession {
                case .idle, .loading:
                    ProgressView("Loading last session…")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal)
                case .loaded(let session):
                    if let session {
                        lastSessionCard(session)
                    } else {
                        ContentUnavailableView(
                            "No Sessions Yet",
                            systemImage: "clock.badge.questionmark",
                            description: Text("Your most recent drive will appear here after you finish recording.")
                        )
                        .padding(.horizontal)
                    }
                case .failed(let message):
                    ContentUnavailableView(
                        "Unable to Load Home Data",
                        systemImage: "exclamationmark.triangle",
                        description: Text(message)
                    )
                    .padding(.horizontal)
                }

                storageSection
            }
        }
        .navigationTitle("BlackBox")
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
                thermalMonitor: ThermalMonitor()
            ),
            settings: AppSettings(),
            sessionLibraryRefreshController: SessionLibraryRefreshController(),
            onStartRecording: {},
            onOpenLastSession: { _ in }
        )
    }
}

private extension HomeView {
    var startRecordingButton: some View {
        Button(action: onStartRecording) {
            VStack {
                Image(systemName: "record.circle.fill")
                    .font(.system(size: 64))
                    .accessibilityHidden(true)

                Text("Start Recording")
                    .font(.title3.bold())
            }
            .foregroundStyle(.white)
            .frame(width: 200, height: 200)
            .background(.red)
            .clipShape(.circle)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 40)
        .padding(.bottom)
        .accessibilityLabel("Start recording")
    }

    func lastSessionCard(_ session: Session) -> some View {
        Button {
            onOpenLastSession(session.id)
        } label: {
            VStack(alignment: .leading) {
                Text("Last Session")
                    .font(.headline)

                HStack {
                    Label(
                        session.startTime.formatted(date: .abbreviated, time: .shortened),
                        systemImage: "calendar"
                    )

                    Spacer()

                    Label(
                        formattedDistance(session.totalDistanceMetres),
                        systemImage: "road.lanes"
                    )
                }
                .foregroundStyle(.secondary)

                HStack {
                    Label(
                        formattedAverageSpeed(session.averageSpeedKmh),
                        systemImage: "speedometer"
                    )

                    Spacer()

                    Label(
                        formattedDuration(start: session.startTime, end: session.endTime),
                        systemImage: "clock"
                    )
                }
                .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.plain)
        .cardStyle()
        .padding(.horizontal)
        .accessibilityLabel("Open last session details")
    }

    var storageSection: some View {
        VStack(alignment: .leading) {
            Text("Storage")
                .font(.headline)

            if let storageCapGB = viewModel.storageCapGB,
               let storageUsageFraction = viewModel.storageUsageFraction {
                HStack {
                    Text(
                        "\(formattedStorageUsed) of \(storageCapGB.formatted(.number)) GB used"
                    )
                    .foregroundStyle(.secondary)

                    Spacer()

                    if viewModel.isStorageWarning {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.yellow)
                            .accessibilityHidden(true)
                    }
                }

                ProgressView(value: storageUsageFraction)
                    .tint(viewModel.isStorageWarning ? .red : .accentColor)

                if viewModel.isStorageWarning {
                    storageWarningBanner
                }
            } else {
                Text("\(formattedStorageUsed) used")
                    .foregroundStyle(.secondary)

                Text("No storage cap is currently set.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                if viewModel.isStorageWarning {
                    storageWarningBanner
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
        .padding(.horizontal)
        .padding(.bottom)
    }

    var formattedStorageUsed: String {
        viewModel.totalStorageUsedBytes.formatted(.byteCount(style: .file))
    }

    @ViewBuilder
    var storageWarningBanner: some View {
        if let remainingBytes = viewModel.remainingManagedBytes {
            HStack {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(AppTheme.warningColor)
                    .accessibilityHidden(true)

                Text("Storage running low. \(remainingBytes.formatted(.byteCount(style: .file))) remaining before recording is paused.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            .padding()
            .background(AppTheme.warningColor.opacity(0.12))
            .clipShape(.rect(cornerRadius: 12))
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

    func formattedDistance(_ metres: Double) -> String {
        if metres >= 1_000 {
            return "\((metres / 1_000).formatted(.number.precision(.fractionLength(1)))) km"
        }

        return "\(metres.formatted(.number.precision(.fractionLength(0)))) m"
    }

    func formattedAverageSpeed(_ speedKmh: Double) -> String {
        settings.formatSpeed(speedKmh, includeAverageSuffix: true)
    }

    func formattedDuration(start: Date, end: Date?) -> String {
        let duration = max(0, (end ?? .now).timeIntervalSince(start))
        return Duration.seconds(duration).formatted(
            .time(pattern: .hourMinuteSecond(padHourToLength: 2))
        )
    }
}
