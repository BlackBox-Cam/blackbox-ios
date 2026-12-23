import SwiftUI

/// Recording a trip without video: a full-screen live map with the TRIP timer and GPS pills,
/// where a planned trip is heading, and a bottom panel with speed, distance and Stop.
/// A trip-only drive has no Pause; Stop always saves.
struct TrackingTripView: View {
    let controller: TrackingTripController
    var planID: String? = nil
    let attachmentStore: TripAttachmentStore
    let onSaved: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var dismissedAutoStartBanner = false
    @State private var dismissedLocationDialog = false
    @State private var showsCaptureOptions = false
    @State private var pendingCapture: (TripAttachment.Kind, Bool)?
    @State private var captureSheetHeight: CGFloat = 420
    @State private var capture: TripAttachmentCaptureViewModel?
    @State private var availableDraft: TripAttachment?
    @State private var savedCaptureCount = 0
    @State private var addStopTracker: TripStopTracker?

    /// Room the bottom panel takes, so the map keeps your position above it.
    private static let panelHeight: CGFloat = 262
    /// Room the pills and destination card take at the top.
    private static let overlayHeight: CGFloat = 150

    var body: some View {
        ZStack {
            LiveTrackingMap(fixes: controller.displayFixes, plan: controller.plan, stops: stopPins)
                .safeAreaPadding(.top, Self.overlayHeight)
                .safeAreaPadding(.bottom, Self.panelHeight)
                .ignoresSafeArea()

            VStack(spacing: Spacing.s10) {
                topOverlays
                Spacer(minLength: 0)
                if controller.isRecoveredPause {
                    Text("Recording paused after interruption")
                        .textStyle(.caption)
                    Button("Resume GPS recording") { Task { await controller.resumeRecoveredTrip() } }
                        .buttonStyle(.blackBox(.primary))
                }
                TripControlPanel(
                    phase: phase,
                    speed: controller.speedValue,
                    unit: controller.speedUnitLabel,
                    topSpeed: controller.formattedTopSpeed,
                    distance: controller.formattedDistance,
                    duration: controller.formattedDuration,
                    startFailureMessage: controller.startFailureMessage,
                    capture: controller.attachmentSessionID == nil ? nil : TripControlPanel.Capture(
                        savedCount: savedCaptureCount,
                        hasDraft: availableDraft != nil,
                        onCapture: { showsCaptureOptions = true },
                        onReviewDraft: { if let availableDraft { showDraft(availableDraft) } },
                        onAddStop: { addStopTracker = controller.stopTrackerForAdding() }
                    ),
                    onStop: { Task { await controller.stop() } },
                    onRetry: retry,
                    onLeave: { dismiss() }
                )
            }

            if showsLocationDialog {
                Palette.scrim
                    .ignoresSafeArea()
                    .accessibilityHidden(true)
                AccessOffDialog(kind: .location, onOpenSettings: {}, onDismiss: {
                    dismissedLocationDialog = true
                    dismiss()
                })
            }
        }
        .background(Palette.surface)
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .task(id: controller.authorizationStatus) {
            await controller.startIfAuthorized(planID: planID)
        }
        .task(id: controller.attachmentSessionID) {
            guard let id = controller.attachmentSessionID else {
                availableDraft = nil
                savedCaptureCount = 0
                return
            }
            await refreshDraft(sessionID: id)
            for await _ in NotificationCenter.default.notifications(named: TripAttachmentStore.didChange, object: nil) {
                guard !Task.isCancelled else { return }
                await refreshDraft(sessionID: id)
            }
        }
        .addStopFlow(tracker: $addStopTracker)
        .sheet(isPresented: $showsCaptureOptions, onDismiss: openPendingCapture) {
            CaptureMomentSheet { kind, includesAudio in
                pendingCapture = (kind, includesAudio)
                showsCaptureOptions = false
            }
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { captureSheetHeight = $0 }
            .presentationDetents([.height(captureSheetHeight)])
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(Radius.xxl)
            .presentationBackground(Palette.surface)
        }
        .fullScreenCover(item: $capture, onDismiss: finishNavigation) { model in
            TripAttachmentCaptureView(
                model: model,
                tripIsLive: controller.attachmentSessionID == model.sessionID && controller.state == .recording,
                tripClock: controller.formattedDuration
            ) {
                Task { await controller.stop() }
            }
        }
        .onChange(of: controller.state) { _, state in
            switch state {
            case .stopping, .saveFailed, .completed:
                capture?.endCapture()
                if capture == nil { finishNavigation() }
            default:
                break
            }
        }
    }

    /// Opens the camera once the chooser sheet has gone, so the two don't overlap.
    private func openPendingCapture() {
        guard let pending = pendingCapture else { return }
        let (kind, includesAudio) = pending
        pendingCapture = nil
        guard let id = controller.attachmentSessionID else { return }
        capture = TripAttachmentCaptureViewModel(
            kind: kind, sessionID: id, store: attachmentStore, includesAudio: includesAudio
        ) {
            controller.attachmentFixes
        }
    }

    private func showDraft(_ draft: TripAttachment) {
        capture = TripAttachmentCaptureViewModel(
            kind: draft.kind, sessionID: draft.sessionID, store: attachmentStore, existingDraft: draft
        ) { [] }
    }

    private func refreshDraft(sessionID: String) async {
        let items = try? await attachmentStore.database.fetchAttachments(sessionID: sessionID)
        guard !Task.isCancelled, controller.attachmentSessionID == sessionID else { return }
        availableDraft = items?.first { $0.state == .draft }
        savedCaptureCount = items?.filter { $0.state == .saved }.count ?? 0
    }

    private func finishNavigation() {
        if case .completed(let id) = controller.state { onSaved(id) }
    }

    // MARK: Top overlays

    private var topOverlays: some View {
        VStack(alignment: .leading, spacing: Spacing.s10) {
            HStack(spacing: Spacing.s8) {
                tripPill
                Spacer(minLength: 0)
                GPSHUDPill(status: controller.gpsStatus)
            }

            if let tracker = controller.stopTracker, !tracker.stops.isEmpty,
               controller.state == .recording || controller.state == .paused || controller.isRecoveredPause {
                // A trip without a plan shows the card only while there's a stop to show.
                if controller.plan != nil || tracker.activeVisit != nil || tracker.nextStop != nil {
                    TripStopControls(
                        tracker: tracker,
                        end: controller.plan?.end,
                        stopsAutomatically: controller.plan?.automatic ?? true,
                        remainingMetres: controller.remainingMetres
                    )
                }
            } else if let plan = controller.plan {
                TripDestinationCard(
                    destination: plan.end.name,
                    stopsAutomatically: plan.automatic ?? true,
                    remainingMetres: controller.remainingMetres
                )
            }

            if showsAutoStartBanner {
                NoticeBanner(
                    icon: .autoStart,
                    title: "Started automatically at \(startTime)",
                    message: controller.plan?.requestedMode == .video
                        ? "BlackBox was in the background, so this trip has no video."
                        : "BlackBox started this planned trip as you set off.",
                    tone: .positive,
                    surface: .overFootage,
                    onDismiss: { dismissedAutoStartBanner = true }
                )
                .transition(.opacity)
            }
        }
        .padding(.horizontal, Spacing.s16)
        .padding(.top, Spacing.s8)
        .animation(.easeInOut(duration: 0.2), value: dismissedAutoStartBanner)
    }

    private var stopPins: [TripStopPin] {
        guard let tracker = controller.stopTracker else { return [] }
        return TripStopPin.pins(stops: tracker.stops, visit: tracker.visit(for:))
    }

    private var tripPill: some View {
        HUDPill {
            if controller.state == .recording {
                RecordingDot()
            }
            Text(pillLabel)
            Text(controller.formattedDuration)
                .monospacedDigit()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(pillLabel == "TRIP" ? "Recording trip" : pillLabel.capitalized), \(controller.formattedDuration)")
    }

    // MARK: State

    private var phase: TripControlPanel.Phase {
        switch controller.state {
        case .idle, .starting, .awaitingPermission, .completed: .starting
        case .startFailed: .startFailed
        case .recording, .paused: .live
        case .stopping: .saving
        case .saveFailed: .failed
        }
    }

    private var pillLabel: String {
        switch controller.state {
        case .paused: "PAUSED"
        case .stopping, .saveFailed, .completed: "ENDED"
        default: "TRIP"
        }
    }

    private var showsAutoStartBanner: Bool {
        controller.startReason == .automatic && !dismissedAutoStartBanner
            && (controller.state == .recording || controller.state == .paused)
    }

    private var showsLocationDialog: Bool {
        controller.state == .awaitingPermission && controller.gpsStatus == .off && !dismissedLocationDialog
    }

    private var startTime: String {
        (controller.startedAt ?? .now).formatted(date: .omitted, time: .shortened)
    }

    private func retry() {
        switch controller.state {
        case .saveFailed:
            Task { await controller.retrySave() }
        case .startFailed:
            controller.prepareNewDrive()
            Task { await controller.startIfAuthorized(planID: planID) }
        default:
            break
        }
    }
}
