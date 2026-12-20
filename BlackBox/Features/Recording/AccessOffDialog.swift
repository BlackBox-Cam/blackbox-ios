import SwiftUI
import UIKit

/// Shown when a recording can't start because camera or location access is off.
/// Camera off still offers a trip without video; location off has no fallback, since a trip needs location.
/// Present it over a `Palette.scrim` layer.
struct AccessOffDialog: View {
    enum Kind {
        case camera
        case location
    }

    let kind: Kind
    /// Camera only: record this drive as a trip instead.
    var onRecordTripOnly: (() -> Void)?
    /// After opening Settings. Defaults to dismissing; the trip screen keeps the dialog up instead,
    /// since the trip starts by itself once access is allowed.
    var onOpenSettings: (() -> Void)?
    let onDismiss: () -> Void

    @Environment(\.openURL) private var openURL

    var body: some View {
        AlertDialogCard(
            icon: kind == .camera ? .cameraOff : .gpsOff,
            title: kind == .camera ? "Camera access is off" : "Location access is off",
            message: kind == .camera
                ? "Allow camera access in Settings to record video. You can still record this drive as a trip, without camera or microphone."
                : "A trip records your route, speed and distance, so it needs your location. Allow location access in Settings to start.",
            tone: .warning
        ) {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    openURL(url)
                }
                (onOpenSettings ?? onDismiss)()
            }
            .buttonStyle(.blackBox(.primary))

            if kind == .camera, let onRecordTripOnly {
                Button("Record trip only instead", action: onRecordTripOnly)
                    .buttonStyle(.blackBox(.secondary))
            }

            Button("Not now", action: onDismiss)
                .buttonStyle(.blackBox(.ghost))
        }
        .padding(.horizontal, Spacing.s20)
    }
}

#Preview("Camera") {
    AccessOffDialog(kind: .camera, onRecordTripOnly: {}, onDismiss: {})
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.scrim)
}

#Preview("Location") {
    AccessOffDialog(kind: .location, onDismiss: {})
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.scrim)
}
