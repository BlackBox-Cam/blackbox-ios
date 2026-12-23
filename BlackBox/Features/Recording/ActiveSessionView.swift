import SwiftUI
internal import AVFoundation

/// The recording screen, always in landscape: footage on the left with the HUD over it,
/// and the Mute / Stop / Pause rail on the right.
struct ActiveSessionView: View {
    @AppStorage(AppSettings.markMomentKey) private var showsMarkMoment = true
    @State private var viewModel: ActiveSessionViewModel
    @State private var showThermalAlert = false
    @State private var startupError: String?
    @State private var showStartupError = false
    @State private var hasAcknowledgedThermalEpisode = false
    @State private var dismissedBanner: RecordingAlertBanner.Kind?
    @State private var interfaceOrientation: UIInterfaceOrientation = .unknown
    /// Which camera fills the footage on a both-cameras drive; the other is the inset.
    @State private var fullCameraRole: TripVideoRole = .rear
    @State private var dismissedStoppedRole: TripVideoRole?
    @State private var addStopTracker: TripStopTracker?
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
        .animation(.easeOut(duration: 0.2), value: viewModel.lastMarkedAt)
        .toolbar(.hidden, for: .tabBar)
        // The way out of a drive is Stop. Back stays only until recording starts, so a drive
        // that couldn't start can still be left.
        .navigationBarBackButtonHidden(viewModel.sessionState != .idle)
        .statusBarHidden()
        .addStopFlow(tracker: $addStopTracker)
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
                DualCameraRecordingPreview(viewModel: viewModel, leadingInset: leadingInset, fullRole: $fullCameraRole)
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

                Spacer(minLength: Spacing.s12)

                HStack(alignment: .bottom) {
                    SpeedDisplay(
                        currentSpeed: viewModel.currentSpeed,
                        unitLabel: viewModel.speedUnitLabel,
                        detail: speedDetail
                    )

                    Spacer(minLength: Spacing.s12)

                    VStack(alignment: .trailing, spacing: Spacing.s8) {
                        if isRecordingOrPaused {
                            AddStopHUDButton { addStopTracker = viewModel.stopTrackerForAdding() }
                        }
                        if isRecordingOrPaused, showsMarkMoment {
                            MarkMomentButton(isMarking: viewModel.isMarkingMoment) {
                                Task { await viewModel.markMoment() }
                            }
                        }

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

            hudCards
                .padding(.top, DualCameraRecordingPreview.insetTop)
                .padding(.leading, leadingInset + (viewModel.usesDualCamera ? DualCameraRecordingPreview.insetSize.width + Spacing.s16 : 0))
                .padding(.trailing, Self.hudInset)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            centrePill
                .allowsHitTesting(false)
                .padding(.top, Self.hudInset)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .task(id: viewModel.bookmarkMessage) {
            guard viewModel.bookmarkMessage != nil else { return }
            do { try await Task.sleep(for: .seconds(4)) } catch { return }
            viewModel.dismissBookmarkMessage()
        }
        .clipped()
    }

    /// Warnings and the planned stop, under the top pills and beside the camera inset.
    private var hudCards: some View {
        VStack(alignment: .leading, spacing: Spacing.s8) {
            RecordingAlertBanner(
                storageWarningState: viewModel.storageWarningState,
                isThermallyThrottled: viewModel.isThermallyThrottled,
                recordingPreset: viewModel.effectiveRecordingPreset,
                dismissedKind: dismissedBanner,
                onDismiss: { dismissedBanner = $0 }
            )
            .frame(maxWidth: viewModel.usesDualCamera ? recordingHUDCardWidth : 380)

            if viewModel.usesDualCamera {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    if let stopped = stoppedRole(at: context.date), stopped != dismissedStoppedRole {
                        CameraStoppedCard(stoppedRole: stopped) { dismissedStoppedRole = stopped }
                    }
                }
            }

            if viewModel.needsSaveRetry {
                Button("Retry saving drive", action: stopAndSave)
                    .buttonStyle(.blackBox(.secondary))
                    .frame(maxWidth: recordingHUDCardWidth)
            } else if viewModel.isRecoveredPause {
                hudNote("Recording paused after interruption")
            }

            if isRecordingOrPaused, let tracker = viewModel.stopTracker {
                RecordingStopCard(tracker: tracker)
            }

            if let message = viewModel.bookmarkMessage, viewModel.lastMarkedAt == nil {
                hudNote(message)
            }

            if viewModel.showsIncidentPilot {
                hudNote("Incident suggestion pilot is on")
            }
        }
    }

    /// "Moment marked · 08:36:51" after a mark; otherwise the camera hint.
    @ViewBuilder
    private var centrePill: some View {
        if let markedAt = viewModel.lastMarkedAt {
            MomentMarkedPill(markedAt: markedAt)
                .transition(.opacity)
        } else if viewModel.usesDualCamera {
            BothCamerasHintPill()
        } else {
            CameraSwitchHint()
        }
    }

    private func hudNote(_ text: String) -> some View {
        Text(text)
            .textStyle(.label, weight: .semibold)
            .foregroundStyle(Palette.onHud)
            .padding(.vertical, Spacing.s8)
            .padding(.horizontal, Spacing.s12)
            .background(Palette.hud, in: .capsule)
    }

    private var isRecordingOrPaused: Bool {
        !viewModel.needsSaveRetry
            && (viewModel.sessionState == .recording || viewModel.sessionState == .paused)
    }

    /// The camera that has stopped while the other keeps recording, on a both-cameras drive.
    private func stoppedRole(at date: Date) -> TripVideoRole? {
        guard viewModel.usesDualCamera, viewModel.sessionState == .recording else { return nil }
        let rear = viewModel.isFeedRecording(.rear, at: date)
        let front = viewModel.isFeedRecording(.front, at: date)
        if rear && !front { return .front }
        if front && !rear { return .rear }
        return nil
    }

    private var bannerKind: RecordingAlertBanner.Kind? {
        RecordingAlertBanner.kind(
            storageWarningState: viewModel.storageWarningState,
            isThermallyThrottled: viewModel.isThermallyThrottled
        )
    }
}

private extension ActiveSessionView {
    /// "Top 88 · Rear camera" ("Both cameras", or "Rear camera only" once the front has stopped),
    /// plus the lowered resolution ("· 720p") while the phone is warm.
    var speedDetail: String {
        let camera: String
        if viewModel.usesDualCamera {
            switch stoppedRole(at: .now) {
            case .front: camera = "Rear camera only"
            case .rear: camera = "Front camera only"
            default: camera = "Both cameras"
            }
        } else {
            camera = viewModel.cameraPosition == .front ? "Front camera" : "Rear camera"
        }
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
