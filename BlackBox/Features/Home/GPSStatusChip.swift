import SwiftUI

/// Home's GPS chip, top right of the header: "GPS ready", "Location not set up" or "Location off".
struct GPSStatusChip: View {
    let status: GPSStatus

    var body: some View {
        StatusChip(text: text, tone: tone, showsDot: status == .ready)
            .accessibilityLabel(accessibilityLabel)
    }

    private var text: String {
        switch status {
        case .ready: "GPS ready"
        case .searching: "Finding GPS"
        case .notSetUp: "Location not set up"
        case .off: "Location off"
        }
    }

    private var tone: StatusChip.Tone {
        switch status {
        case .ready: .positive
        case .searching, .notSetUp: .neutral
        case .off: .warning
        }
    }

    private var accessibilityLabel: String {
        switch status {
        case .ready: "GPS ready"
        case .searching: "Finding GPS"
        case .notSetUp: "Location not set up. You'll be asked when you start recording."
        case .off: "Location off. Speed and position won't be recorded. Turn it on in Settings."
        }
    }
}
