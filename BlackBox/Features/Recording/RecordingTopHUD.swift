import SwiftUI

/// Top-left recording status (blinking REC dot or PAUSED, with elapsed time) and,
/// top-right, the muted indicator and GPS pill.
struct RecordingTopHUD: View {
    let sessionState: ActiveSessionViewModel.SessionState
    let formattedTime: String
    let isMuted: Bool
    let gpsStatus: GPSStatus

    var body: some View {
        HStack(alignment: .top) {
            HUDPill {
                if sessionState == .paused {
                    Image(systemName: Icon.pause.systemName)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Palette.warning)
                        .accessibilityHidden(true)

                    Text("PAUSED")
                        .foregroundStyle(Palette.warning)
                } else {
                    RecordingDot()
                    Text("REC")
                }

                Text(formattedTime)
                    .textStyle(.numericLabel, weight: .semibold)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(statusAccessibilityLabel)

            Spacer()

            HStack(spacing: Spacing.s8) {
                if isMuted {
                    HUDPill {
                        Image(systemName: Icon.micOff.systemName)
                            .font(.system(size: 13, weight: .semibold))
                            .accessibilityHidden(true)
                        Text("Muted")
                    }
                    .accessibilityElement(children: .combine)
                }

                GPSHUDPill(status: gpsStatus)
            }
        }
    }

    private var statusAccessibilityLabel: String {
        sessionState == .paused
            ? "Recording paused, \(formattedTime) recorded"
            : "Recording, \(formattedTime) elapsed"
    }
}
