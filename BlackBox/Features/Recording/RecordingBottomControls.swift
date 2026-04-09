import SwiftUI

struct RecordingBottomControls: View {
    let isMuted: Bool
    let sessionState: ActiveSessionViewModel.SessionState
    let onToggleMute: () -> Void
    let onTogglePause: () -> Void
    let onStop: () -> Void

    var body: some View {
        HStack(spacing: 40) {
            Button {
                onToggleMute()
            } label: {
                Image(systemName: isMuted ? "mic.slash.fill" : "mic.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(isMuted ? .yellow : .white)
                    .frame(width: 56, height: 56)
                    .background(isMuted ? .yellow.opacity(0.2) : Color(.systemGray5))
                    .clipShape(Circle())
            }
            .accessibilityLabel(isMuted ? "Unmute audio" : "Mute audio")
            .recordingTouchTarget()
            .sensoryFeedback(.selection, trigger: isMuted)

            Button {
                onTogglePause()
            } label: {
                Image(systemName: sessionState == .paused
                    ? "play.circle.fill"
                    : "pause.circle.fill"
                )
                .font(.system(size: 36))
                .foregroundStyle(sessionState == .paused ? .blue : .white)
                .frame(width: 72, height: 72)
            }
            .accessibilityLabel(sessionState == .paused ? "Resume recording" : "Pause recording")
            .recordingTouchTarget()
            .sensoryFeedback(.impact, trigger: sessionState)

            Button {
                onStop()
            } label: {
                Image(systemName: "stop.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(.white)
                    .frame(width: 56, height: 56)
                    .background(.red)
                    .clipShape(Circle())
            }
            .accessibilityLabel("End session")
            .recordingTouchTarget()
        }
        .padding(.bottom, 48)
        .padding(.top, 20)
        .frame(maxWidth: .infinity)
        .background(.black.opacity(0.4))
    }
}
