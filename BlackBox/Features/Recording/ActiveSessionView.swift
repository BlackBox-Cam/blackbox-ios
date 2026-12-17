import SwiftUI
internal import AVFoundation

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
            Palette.camera
                .ignoresSafeArea()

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

            VStack(alignment: .leading, spacing: Spacing.s12) {
                // Re-checks every second so a lost or stale fix shows even when no update arrives.
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    RecordingTopHUD(
                        sessionState: viewModel.sessionState,
                        formattedTime: viewModel.formattedElapsedTime,
                        isMuted: viewModel.isMuted,
                        gpsStatus: viewModel.gpsStatus(at: context.date)
                    )
                }

                RecordingAlertBanner(
                    storageWarningState: viewModel.storageWarningState,
                    isThermallyThrottled: viewModel.isThermallyThrottled,
                    recordingPreset: viewModel.effectiveRecordingPreset
                )

                SpeedDisplay(
                    currentSpeed: viewModel.currentSpeed,
                    unitLabel: viewModel.speedUnitLabel,
                    detail: speedDetail
                )

                Spacer(minLength: Spacing.s12)

                CameraSwitchHint()
                    .frame(maxWidth: .infinity)

                HStack(alignment: .bottom) {
                    LiveTimestamp()

                    Spacer()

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
                }
            }
            .padding(.horizontal, Spacing.s16)
            .padding(.top, Spacing.s8)
            .padding(.bottom, Spacing.s12)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                RecordingBottomControls(
                    segmentStatus: { viewModel.segmentStatus(at: $0) },
                    distance: viewModel.formattedDistance,
                    isMuted: viewModel.isMuted,
                    sessionState: viewModel.sessionState,
                    onToggleMute: { viewModel.toggleMute() },
                    onTogglePause: { viewModel.togglePause() },
                    onStop: stopAndSave
                )
            }

            if viewModel.isPausedForStorage {
                StoragePausedDialog(
                    remainingBytes: viewModel.storageWarningState.remainingBytes,
                    isFreeingSpace: viewModel.isFreeingSpace,
                    couldNotFreeSpace: viewModel.couldNotFreeSpace,
                    onFreeUpSpace: {
                        Task { await viewModel.freeUpSpaceAndResume() }
                    },
                    onEndDrive: stopAndSave
                )
                .transition(.opacity)
            } else if showThermalAlert {
                OverheatingDialog(
                    onEndDrive: {
                        showThermalAlert = false
                        stopAndSave()
                    },
                    onKeepRecording: {
                        hasAcknowledgedThermalEpisode = true
                        showThermalAlert = false
                    }
                )
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: showThermalAlert)
        .animation(.easeOut(duration: 0.2), value: viewModel.isPausedForStorage)
        .toolbar(.hidden, for: .tabBar)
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
    }
}

private extension ActiveSessionView {
    /// "Rear camera", plus a note while the phone is warm and quality is reduced.
    /// "Top 88 · Rear camera", plus the lowered resolution ("· 720p") while the phone is warm.
    var speedDetail: String {
        let camera = viewModel.cameraPosition == .front ? "Front camera" : "Rear camera"
        var parts = ["Top \(viewModel.formattedTopSpeed)", camera]
        if viewModel.isThermallyThrottled {
            parts.append(viewModel.currentResolutionLabel ?? "lower quality")
        }
        return parts.joined(separator: " · ")
    }

    func stopAndSave() {
        Task {
            if let sessionId = await viewModel.stopSession() {
                onStopSession(sessionId)
            }
        }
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
