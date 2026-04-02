import SwiftUI

struct VideoPlayerView: View {
    let sessionId: String

    var body: some View {
        VStack(spacing: 16) {
            Text("Video Player — placeholder")
                .foregroundStyle(.secondary)

            Text("Session ID: \(sessionId)")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .navigationTitle("Player")
    }
}

#Preview {
    NavigationStack {
        VideoPlayerView(sessionId: "example")
    }
}

