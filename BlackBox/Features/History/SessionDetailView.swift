import SwiftUI

struct SessionDetailView: View {
    let sessionId: String
    let onPlay: (_ sessionId: String) -> Void
    let onMerge: (_ sessionId: String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Session Detail")
                .font(.title2.bold())

            Text("Review this session, play it back, or start a merge from the original session media.")
                .foregroundStyle(.secondary)

            Text("Session ID: \(sessionId)")
                .font(.footnote)
                .foregroundStyle(.secondary)

            VStack {
                Button("Play Video", systemImage: "play.rectangle") {
                    onPlay(sessionId)
                }
                .minimumTouchTarget(height: TouchTarget.minimum)
                .buttonStyle(.borderedProminent)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel("Play session video")

                Button("Merge Session", systemImage: "square.stack.3d.down.right") {
                    onMerge(sessionId)
                }
                .minimumTouchTarget(height: TouchTarget.minimum)
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel("Merge session media")

            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Spacer()
        }
        .padding()
        .navigationTitle("Detail")
    }
}

#Preview {
    NavigationStack {
        SessionDetailView(sessionId: "example", onPlay: { _ in }, onMerge: { _ in })
    }
}
