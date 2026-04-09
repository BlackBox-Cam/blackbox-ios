import SwiftUI

struct ActiveSessionView: View {
    @State private var viewModel: ActiveSessionViewModel
    @State private var showThermalAlert = false
    @State private var hasAcknowledgedThermalEpisode = false
    let onStopSession: (_ sessionId: String) -> Void

    init(viewModel: ActiveSessionViewModel, onStopSession: @escaping (_ sessionId: String) -> Void) {
        _viewModel = State(wrappedValue: viewModel)
        self.onStopSession = onStopSession
    }

    var body: some View {
        ZStack {
            CameraPreviewRepresentable(
                session: viewModel.captureSession,
                cameraPosition: viewModel.cameraPosition
            )
                .ignoresSafeArea()
                .onTapGesture(count: 2) {
                    viewModel.toggleCamera()
                }
                .accessibilityLabel("Camera preview")
                .accessibilityHint("Double-tap to switch cameras")

            VStack(spacing: 0) {
                RecordingTopHUD(
                    sessionState: viewModel.sessionState,
                    formattedTime: viewModel.formattedElapsedTime,
                    currentSpeed: viewModel.currentSpeed,
                    speedUnitLabel: viewModel.speedUnitLabel,
                    isMuted: viewModel.isMuted
                )

                Spacer()

                storageWarningBanner

                RecordingZoomControl(
                    zoomFactors: viewModel.availableZoomFactors,
                    selectedZoomFactor: viewModel.currentZoomFactor,
                    labelForZoomFactor: { factor in
                        viewModel.formattedZoomFactor(factor)
                    },
                    onSelectZoomFactor: { factor in
                        viewModel.setZoomFactor(factor)
                    }
                )

                RecordingBottomControls(
                    isMuted: viewModel.isMuted,
                    sessionState: viewModel.sessionState,
                    onToggleMute: { viewModel.toggleMute() },
                    onTogglePause: { viewModel.togglePause() },
                    onStop: {
                        Task {
                            if let sessionId = await viewModel.stopSession() {
                                onStopSession(sessionId)
                            }
                        }
                    }
                )
            }
        }
        .task {
            await viewModel.onAppear()
        }
        .onChange(of: viewModel.completedSessionID) { _, sessionId in
            guard let sessionId else { return }
            onStopSession(sessionId)
        }
        .onChange(of: viewModel.shouldShowThermalWarning) { _, shouldShowWarning in
            if shouldShowWarning {
                guard !hasAcknowledgedThermalEpisode else { return }
                showThermalAlert = true
            } else {
                showThermalAlert = false
                hasAcknowledgedThermalEpisode = false
            }
        }
        .alert("Phone is Overheating", isPresented: $showThermalAlert) {
            Button("Continue Recording") {
                hasAcknowledgedThermalEpisode = true
            }
            Button("End Session", role: .destructive) {
                Task {
                    if let sessionId = await viewModel.stopSession() {
                        onStopSession(sessionId)
                    }
                }
            }
        } message: {
            Text("Your phone is getting very hot. Recording quality has been reduced. Consider ending the session or repositioning the phone out of direct sunlight.")
        }
    }
}

private extension ActiveSessionView {
    @ViewBuilder
    var storageWarningBanner: some View {
        switch viewModel.storageWarningState {
        case .ok:
            EmptyView()
        case .warning(let remainingBytes):
            storageBanner(
                systemImage: "exclamationmark.triangle.fill",
                iconColor: AppTheme.warningColor,
                backgroundColor: AppTheme.warningColor.opacity(0.15),
                message: "Storage running low. \(remainingBytes.formatted(.byteCount(style: .file))) remaining."
            )
        case .critical:
            storageBanner(
                systemImage: "xmark.octagon.fill",
                iconColor: .red,
                backgroundColor: .red.opacity(0.15),
                message: "Storage critically low. Recording paused."
            )
        }
    }

    func storageBanner(
        systemImage: String,
        iconColor: Color,
        backgroundColor: Color,
        message: String
    ) -> some View {
        HStack {
            Image(systemName: systemImage)
                .foregroundStyle(iconColor)
                .accessibilityHidden(true)

            Text(message)
                .font(.caption)
        }
        .accessibilityElement(children: .combine)
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(backgroundColor)
        .clipShape(.rect(cornerRadius: 12))
        .padding(.horizontal)
        .padding(.bottom, 12)
    }
}

#Preview {
    let database = try! DatabaseManager()

    NavigationStack {
        ActiveSessionView(
            viewModel: ActiveSessionViewModel(
                cameraService: CameraService(),
                locationService: LocationService(),
                speedService: SpeedService(),
                thermalMonitor: ThermalMonitor(),
                audioSessionService: AudioSessionService(),
                storageService: StorageService(database: database),
                database: database,
                activeVideoCodec: .hevc,
                recordsAudio: true,
                appSettings: AppSettings()
            ),
            onStopSession: { _ in }
        )
    }
}
