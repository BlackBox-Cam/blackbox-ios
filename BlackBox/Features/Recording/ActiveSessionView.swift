import SwiftUI

struct ActiveSessionView: View {
    let onStopSession: (_ sessionId: String) -> Void

    var body: some View {
        VStack(spacing: 16) {
            Text("Active Session — placeholder")
                .foregroundStyle(.secondary)

            Button("Stop Session") {
                onStopSession("placeholder-session-id")
            }
            .buttonStyle(.borderedProminent)
            .accessibilityLabel("Stop session")
        }
        .navigationTitle("Recording")
    }
}

#Preview {
    NavigationStack {
        ActiveSessionView(onStopSession: { _ in })
    }
}

