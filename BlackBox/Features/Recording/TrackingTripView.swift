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
            LiveTrackingMap(fixes: controller.displayFixes)
                .frame(minHeight: 280)
                .overlay(alignment: .top) {
                    HStack {
                        Text("\(title)  \(controller.formattedDuration)")
                            .textStyle(.numericLabel)
                            .foregroundStyle(Palette.onHud)
                            .padding(Spacing.s10)
                            .background(Palette.hud, in: .capsule)
                        Spacer()
                        GPSStatusChip(status: controller.gpsStatus)
                    }
                    .padding(Spacing.s12)
                }
                .clipShape(.rect(cornerRadius: Radius.xxl))

            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: Spacing.s14) { liveMetrics }
                VStack(alignment: .leading, spacing: Spacing.s14) { liveMetrics }
            }

            switch controller.state {
            case .recording, .paused:
                Button(controller.state == .paused ? "Resume" : "Pause", systemImage: controller.state == .paused ? "play.fill" : "pause.fill") {
                    Task { await controller.togglePause() }
                }
                .buttonStyle(.blackBox(.secondary))

                Label("Trip only · No camera or microphone", systemImage: "video.slash")
                    .textStyle(.caption)
                    .foregroundStyle(Palette.inkMuted)
                    .frame(maxWidth: .infinity)
                    .padding(Spacing.s12)
                    .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.md))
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
    @ViewBuilder private var liveMetrics: some View {
        VStack(alignment: .leading, spacing: Spacing.s6) {
            Text(controller.formattedSpeed)
                .textStyle(.progressFigure)
                .foregroundStyle(Palette.ink)
                .accessibilityLabel("Speed: \(controller.formattedSpeed)")
            Text("Driven \(controller.formattedDistance)")
                .textStyle(.caption)
                .foregroundStyle(Palette.inkMuted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)

        if controller.state == .recording || controller.state == .paused {
            Button {
                Task { await controller.stop() }
            } label: {
                VStack(spacing: Spacing.s4) {
                    Image(systemName: "stop.fill")
                        .font(.title2)
                        .foregroundStyle(Palette.onRecord)
                        .frame(width: Metrics.stop, height: Metrics.stop)
                        .background(Palette.recordFill, in: .circle)
                    Text("Stop").textStyle(.label).foregroundStyle(Palette.ink)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Stop and save trip")
        }
    }

    private var title: String {
        switch controller.state {
        case .paused: "Paused"
        case .stopping, .saveFailed: "Drive ended"
        default: "TRIP"
        }
    }

}
