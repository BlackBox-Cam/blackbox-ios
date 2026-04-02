import SwiftUI

struct SessionSummaryView: View {
    let sessionId: String
    let onPlay: (_ sessionId: String) -> Void

    var body: some View {
        VStack(spacing: 16) {
            Text("Session Summary — placeholder")
                .foregroundStyle(.secondary)

            Text("Session ID: \(sessionId)")
                .font(.footnote)
                .foregroundStyle(.secondary)

            Button("Play Video") {
                onPlay(sessionId)
            }
            .buttonStyle(.bordered)
            .accessibilityLabel("Play session video")
        }
        .navigationTitle("Summary")
    }
}

#Preview {
    NavigationStack {
        SessionSummaryView(sessionId: "example", onPlay: { _ in })
    }
}

