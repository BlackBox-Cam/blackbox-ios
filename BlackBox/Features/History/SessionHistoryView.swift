import SwiftUI

struct SessionHistoryView: View {
    let onOpenSession: (_ sessionId: String) -> Void

    var body: some View {
        VStack(spacing: 16) {
            Text("Session History — placeholder")
                .foregroundStyle(.secondary)

            Button("Open Sample Session") {
                onOpenSession("placeholder-session-id")
            }
            .buttonStyle(.bordered)
            .accessibilityLabel("Open sample session")
        }
        .navigationTitle("History")
    }
}

#Preview {
    NavigationStack {
        SessionHistoryView(onOpenSession: { _ in })
    }
}

