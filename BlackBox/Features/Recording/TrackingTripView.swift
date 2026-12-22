import SwiftUI

/// Recording a trip without video: a full-screen live map with the TRIP timer and GPS pills,
/// where a planned trip is heading, and a bottom panel with speed, distance and Stop.
/// A trip-only drive has no Pause; Stop always saves.
struct TrackingTripView: View {
    let controller: TrackingTripController
    var planID: String? = nil
    let onSaved: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var dismissedAutoStartBanner = false
    @State private var dismissedLocationDialog = false

    /// Room the bottom panel takes, so the map keeps your position above it.
    private static let panelHeight: CGFloat = 262
    /// Room the pills and destination card take at the top.
    private static let overlayHeight: CGFloat = 150

    var body: some View {
        ZStack {
            LiveTrackingMap(fixes: controller.displayFixes, plan: controller.plan)
                .safeAreaPadding(.top, Self.overlayHeight)
                .safeAreaPadding(.bottom, Self.panelHeight)
                .ignoresSafeArea()

            VStack(spacing: Spacing.s10) {
                topOverlays
                Spacer(minLength: 0)
                TripControlPanel(
                    phase: phase,
                    speed: controller.speedValue,
                    unit: controller.speedUnitLabel,
                    topSpeed: controller.formattedTopSpeed,
                    distance: controller.formattedDistance,
                    duration: controller.formattedDuration,
                    startFailureMessage: controller.startFailureMessage,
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
        .onChange(of: controller.state) { _, state in
            if case .completed(let id) = state { onSaved(id) }
        }
    }

    // MARK: Top overlays

    private var topOverlays: some View {
        VStack(alignment: .leading, spacing: Spacing.s10) {
            HStack(spacing: Spacing.s8) {
                tripPill
                Spacer(minLength: 0)
                GPSHUDPill(status: controller.gpsStatus)
            }

            if let plan = controller.plan {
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
