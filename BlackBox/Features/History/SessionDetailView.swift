import SwiftUI

struct SessionDetailView: View {
    let sessionId: String
    let onPlay: (_ sessionId: String) -> Void

    var body: some View {
        VStack(spacing: 16) {
            Text("Session Detail — placeholder")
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
        .navigationTitle("Detail")
    }
}

#Preview {
    NavigationStack {
        SessionDetailView(sessionId: "example", onPlay: { _ in })
    }
}

