import SwiftUI
import UIKit

struct TrackingTripView: View {
    let controller: TrackingTripController
    var planID: String? = nil
    let onSaved: (String) -> Void

    @Environment(\.openURL) private var openURL

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.s16) {
                GPSStatusChip(status: controller.gpsStatus)

                switch controller.state {
                case .idle, .starting:
                    ProgressView("Starting GPS-only drive…")
                case .completed:
                    ProgressView("Opening summary…")
                case .awaitingPermission:
                    if controller.gpsStatus == .off {
                        Text("Allow location access in Settings to start a GPS-only drive.")
                        Button("Open Settings") {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                openURL(url)
                            }
                        }
                        .buttonStyle(.blackBox(.primary))
                    } else {
                        Text("Allow location access to record your drive.")
                    }
                case .startFailed:
                    Text("Couldn't start tracking. If another drive is recording, finish it first.")
                    Button("Try Again") {
                        controller.prepareNewDrive()
                        Task { await controller.startIfAuthorized(planID: planID) }
                    }
                    .buttonStyle(.blackBox(.primary))
                case .recording, .paused, .stopping, .saveFailed:
                    TrackingTripMetrics(controller: controller)
                }
            }
            .padding(.horizontal, Spacing.s20)
            .padding(.vertical, Spacing.s16)
        }
        .screenBackground()
        .navigationTitle("GPS-only drive")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(controller.ownsDrive && controller.state != .saveFailed)
        .toolbar(.hidden, for: .tabBar)
        .task(id: controller.authorizationStatus) {
            await controller.startIfAuthorized(planID: planID)
        }
        .onChange(of: controller.state) { _, state in
            if case .completed(let id) = state { onSaved(id) }
        }
    }
}

private struct TrackingTripMetrics: View {
    let controller: TrackingTripController

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s16) {
            Text(title)
                .textStyle(.titleLarge)
                .accessibilityAddTraits(.isHeader)

            Grid(horizontalSpacing: Spacing.s10, verticalSpacing: Spacing.s10) {
                GridRow {
                    SessionSummaryMetricCard(title: "Current speed", value: controller.formattedSpeed)
                    SessionSummaryMetricCard(title: "Duration", value: controller.formattedDuration)
                }
                GridRow {
                    SessionSummaryMetricCard(title: "Distance", value: controller.formattedDistance)
                        .gridCellColumns(2)
                }
            }

            switch controller.state {
            case .recording, .paused:
                Button(controller.state == .paused ? "Resume" : "Pause", systemImage: controller.state == .paused ? "play.fill" : "pause.fill") {
                    Task { await controller.togglePause() }
                }
                .buttonStyle(.blackBox(.secondary))

                Button("Stop and save", systemImage: "stop.fill") {
                    Task { await controller.stop() }
                }
                .buttonStyle(.blackBox(.primary))

                Text("Tracking can be interrupted if iOS limits background location.")
                    .textStyle(.caption)
                    .foregroundStyle(Palette.inkMuted)
            case .stopping:
                ProgressView("Saving drive…")
            case .saveFailed:
                Text("Couldn't save the drive.")
                Button("Retry Save") {
                    Task { await controller.retrySave() }
                }
                .buttonStyle(.blackBox(.primary))
            default:
                EmptyView()
            }
        }
    }
    private var title: LocalizedStringKey {
        switch controller.state {
        case .paused: "Paused"
        case .stopping, .saveFailed: "Drive ended"
        default: "GPS tracking"
        }
    }

}
