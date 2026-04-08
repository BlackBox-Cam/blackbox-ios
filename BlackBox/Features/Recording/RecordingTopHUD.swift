import SwiftUI

struct RecordingTopHUD: View {
    let sessionState: ActiveSessionViewModel.SessionState
    let formattedTime: String
    let currentSpeed: String
    let speedUnitLabel: String
    let isMuted: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            BurnInHUDBox(
                currentSpeed: currentSpeed,
                sessionState: sessionState,
                formattedTime: formattedTime,
                speedUnitLabel: speedUnitLabel
            )

            Spacer()

            if isMuted {
                Image(systemName: "mic.slash.fill")
                    .foregroundStyle(.yellow)
                    .padding(10)
                    .background(
                        .black.opacity(0.55),
                        in: RoundedRectangle(
                            cornerRadius: 10,
                            style: .continuous
                        )
                    )
                    .accessibilityLabel("Audio muted")
            }
        }
        .padding(.horizontal, 16)
    }
}

private struct BurnInHUDBox: View {
    let currentSpeed: String
    let sessionState: ActiveSessionViewModel.SessionState
    let formattedTime: String
    let speedUnitLabel: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(formattedTime)
                .font(.system(size: 18, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white)

            Text("\(currentSpeed) \(speedUnitLabel)")
                .font(.system(size: 20, weight: .bold, design: .monospaced))
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)

    }

    private var accessibilityLabel: String {
        let statePrefix =
            sessionState == .paused ? "Recording paused" : "Recording"
        return
            "\(statePrefix), elapsed \(formattedTime), speed \(currentSpeed) \(speedUnitLabel)"
    }
}
