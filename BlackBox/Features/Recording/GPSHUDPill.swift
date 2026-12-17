import SwiftUI

/// The recording HUD's GPS pill: "GPS" with a good fix, "Finding GPS" without one,
/// "No GPS" when location is off. Weak states use `warning` so they read at a glance.
struct GPSHUDPill: View {
    let status: GPSStatus

    var body: some View {
        HUDPill(foreground: status == .ready ? Palette.onHud : Palette.warning) {
            Image(systemName: status == .off ? Icon.gpsOff.systemName : Icon.gps.systemName)
                .font(.system(size: 13, weight: .semibold))
                .accessibilityHidden(true)

            Text(text)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
    }

    private var text: String {
        switch status {
        case .ready: "GPS"
        case .searching, .notSetUp: "Finding GPS"
        case .off: "No GPS"
        }
    }

    private var accessibilityLabel: String {
        switch status {
        case .ready: "GPS signal good"
        case .searching, .notSetUp: "Finding GPS signal"
        case .off: "Location off, speed is not being recorded"
        }
    }
}
