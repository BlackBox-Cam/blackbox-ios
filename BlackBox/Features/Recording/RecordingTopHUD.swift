import SwiftUI

struct RecordingTopHUD: View {
    let sessionState: ActiveSessionViewModel.SessionState
    let formattedTime: String
    let isMuted: Bool

    var body: some View {
        HStack {
            HStack(spacing: 8) {
                Circle()
                    .fill(sessionState == .paused ? .gray : .red)
                    .frame(width: 12, height: 12)

                Text(formattedTime)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                sessionState == .paused
                    ? "Recording paused, \(formattedTime)"
                    : "Recording, \(formattedTime)"
            )

            Spacer()

            if isMuted {
                Image(systemName: "mic.slash.fill")
                    .foregroundStyle(.yellow)
                    .accessibilityLabel("Audio muted")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 60)
        .padding(.bottom, 12)
        .background(.black.opacity(0.4))
    }
}

