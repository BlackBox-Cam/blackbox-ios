import SwiftUI
internal import AVFoundation

/// The recording screen, always in landscape: footage on the left with the HUD over it,
/// and the Mute / Stop / Pause rail on the right.
struct ActiveSessionView: View {
    @State private var viewModel: ActiveSessionViewModel
    @State private var showThermalAlert = false
    @State private var startupError: String?
    @State private var showStartupError = false
    @State private var hasAcknowledgedThermalEpisode = false
    @State private var dismissedBanner: RecordingAlertBanner.Kind?
    @State private var interfaceOrientation: UIInterfaceOrientation = .unknown
    let planID: String?
    let startReason: TripStartReason
    let onStopSession: (_ sessionId: String) -> Void

    /// The design's rail width.
    private static let railWidth: CGFloat = 140
    /// The Stop button plus 12pt either side: what the rail must keep clear of the camera cutout.
    private static let railClearWidth: CGFloat = Metrics.stop + 2 * Spacing.s12
    /// HUD pills sit 20pt in from the footage's edges (and clear of the cutout on the left).
    private static let hudInset: CGFloat = Spacing.s20

    init(viewModel: ActiveSessionViewModel, planID: String? = nil, startReason: TripStartReason = .manual, onStopSession: @escaping (_ sessionId: String) -> Void) {
        _viewModel = State(wrappedValue: viewModel)
        self.planID = planID
        self.startReason = startReason
        self.onStopSession = onStopSession
    }

    var body: some View {
        ZStack {
            GeometryReader { proxy in
                let insets = proxy.safeAreaInsets
                // iOS reports the same inset on both sides in landscape; only one side has the
                // camera cutout. In `.landscapeLeft` it's on the right, under the rail.
                let cutoutOnRight = interfaceOrientation == .landscapeLeft

                HStack(spacing: 0) {
                    footage(leadingInset: max(insets.leading, Self.hudInset))

                    RecordingControlRail(
                        isMuted: viewModel.isMuted,
                        recordsAudio: viewModel.recordsAudio,
                        sessionState: viewModel.sessionState,
                        onToggleMute: { viewModel.toggleMute() },
                        onTogglePause: { viewModel.togglePause() },
                        onStop: stopAndSave
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.top, Spacing.s12)
                    .padding(.bottom, max(insets.bottom, Spacing.s12))
                    .padding(.trailing, cutoutOnRight ? insets.trailing : 0)
                    // Widens only when the cutout is on the rail's side, so Stop stays clear of it.
                    .frame(width: cutoutOnRight ? max(Self.railWidth, insets.trailing + Self.railClearWidth) : Self.railWidth)
                    .background(Palette.surface)
                }
                .ignoresSafeArea()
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
        .background {
            InterfaceOrientationReader(orientation: $interfaceOrientation)
        }
        .animation(.easeOut(duration: 0.2), value: showThermalAlert)
        .animation(.easeOut(duration: 0.2), value: viewModel.isPausedForStorage)
        .toolbar(.hidden, for: .tabBar)
        // The way out of a drive is Stop. Back stays only until recording starts, so a drive
        // that couldn't start can still be left.
        .navigationBarBackButtonHidden(viewModel.sessionState != .idle)
        .statusBarHidden()
        .onAppear { OrientationLock.set(.landscape) }
        .onDisappear { OrientationLock.reset() }
        .task {
            if let error = await viewModel.onAppear(planID: planID, reason: startReason) {
                startupError = error
                showStartupError = true
            }
        }
        .alert("Recording unavailable", isPresented: $showStartupError, presenting: startupError) { _ in
            Button("OK", role: .cancel) {}
        } message: { error in
            Text(error)
        }
        .alert("Couldn’t resume recording", isPresented: Binding(
            get: { viewModel.recoveryError != nil },
            set: { if !$0 { viewModel.dismissRecoveryError() } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.recoveryError ?? "")
        }
        .alert("Couldn’t save the drive", isPresented: Binding(
            get: { viewModel.saveError != nil },
            set: { if !$0 { viewModel.dismissSaveError() } }
        )) {
            Button("Retry", action: stopAndSave)
            Button("Close", role: .cancel) {}
        } message: {
            Text(viewModel.saveError ?? "")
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
        .onChange(of: bannerKind) { _, kind in
            // A dismissed warning comes back once its condition has ended and returned.
            if kind != dismissedBanner {
                dismissedBanner = nil
            }
        }
    }

    /// The camera preview with the HUD laid over it, as in the design: status and GPS top left
    /// and right, the camera hint top centre, any banner under them, speed and zoom above the
    /// timestamp and segment status at the bottom.
    private func footage(leadingInset: CGFloat) -> some View {
        ZStack {
            Palette.camera

            if viewModel.usesDualCamera {
                DualCameraRecordingPreview(viewModel: viewModel, leadingInset: leadingInset)
            } else {
                CameraPreviewRepresentable(
                    session: viewModel.captureSession,
                    captureEngine: viewModel.captureEngine,
                    isSwitchingCamera: viewModel.isSwitchingCamera
                )
                .onTapGesture(count: 2) { viewModel.toggleCamera() }
                .accessibilityLabel("Camera preview")
                .accessibilityHint("Double-tap to switch cameras")
            }

            VStack(alignment: .leading, spacing: 0) {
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
                    recordingPreset: viewModel.effectiveRecordingPreset,
                    dismissedKind: dismissedBanner,
                    onDismiss: { dismissedBanner = $0 }
                )
                .frame(maxWidth: 380)
                .padding(.top, Spacing.s16)

                if viewModel.needsSaveRetry {
                    Button("Retry saving drive", action: stopAndSave)
                        .buttonStyle(.blackBox(.secondary))
                } else if viewModel.isRecoveredPause {
                    Text("Recording paused after interruption")
                        .textStyle(.label)
                        .foregroundStyle(Palette.onHud)
                        .padding(Spacing.s8)
                        .background(Palette.hud, in: .capsule)
                }
                if viewModel.showsIncidentPilot {
                    Text("Incident suggestion pilot is on")
                        .textStyle(.label)
                        .foregroundStyle(Palette.onHud)
                        .padding(Spacing.s8)
                        .background(Palette.hud, in: .capsule)
                }

                Spacer(minLength: Spacing.s12)

                if !viewModel.needsSaveRetry,
                   viewModel.sessionState == .recording || viewModel.sessionState == .paused {
                    HStack {
                        if let tracker = viewModel.stopTracker {
                            TripStopControls(tracker: tracker)
                        }
                        Button("Mark moment", systemImage: "bookmark") {
                            Task { await viewModel.markMoment() }
                        }
                        .buttonStyle(.bordered)
                        .frame(minHeight: Metrics.touch)
                        .disabled(viewModel.isMarkingMoment)
                        if let message = viewModel.bookmarkMessage {
                            Text(message).font(.caption)
                                .padding(Spacing.s4)
                                .background(.regularMaterial, in: .capsule)
                                .task(id: message) {
                                    do { try await Task.sleep(for: .seconds(4)) } catch { return }
                                    viewModel.dismissBookmarkMessage()
                                }
                        }
                    }
                }

                HStack(alignment: .bottom) {
                    SpeedDisplay(
                        currentSpeed: viewModel.currentSpeed,
                        unitLabel: viewModel.speedUnitLabel,
                        detail: speedDetail
                    )

                    Spacer(minLength: Spacing.s12)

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

                HStack(alignment: .bottom) {
                    LiveTimestamp()

                    Spacer(minLength: Spacing.s12)

                    SegmentStatusPill(
                        segmentStatus: { viewModel.segmentStatus(at: $0) },
                        distance: viewModel.formattedDistance
                    )
                }
                .padding(.top, Spacing.s12)
            }
            .padding(.top, Self.hudInset)
            .padding(.bottom, Self.hudInset)
            .padding(.leading, leadingInset)
            .padding(.trailing, Self.hudInset)

            CameraSwitchHint()
                .allowsHitTesting(false)
                .padding(.top, Self.hudInset)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .clipped()
    }

    private var bannerKind: RecordingAlertBanner.Kind? {
        RecordingAlertBanner.kind(
            storageWarningState: viewModel.storageWarningState,
            isThermallyThrottled: viewModel.isThermallyThrottled
        )
    }
}

private extension ActiveSessionView {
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
                tripController: TripController(database: database),
                activeVideoCodec: .hevc,
                recordsAudio: true,
                appSettings: AppSettings()
            ),
            onStopSession: { _ in }
        )
    }
}
