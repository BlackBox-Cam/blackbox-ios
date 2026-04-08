import SwiftUI

struct SessionMergeEntryView: View {
    @Environment(\.dismiss) private var dismiss

    let sessionId: String

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text("Merge Session Media")
                    .font(.title2.bold())

                Text("This is the raw-session merge entry point for session media. The export flow will be wired in the next task.")
                    .foregroundStyle(.secondary)

                SessionMergeOptionCard(
                    title: "Whole Session",
                    subtitle: "Merge the full recorded session into a later combined output."
                )

                SessionMergeOptionCard(
                    title: "Trimmed Range",
                    subtitle: "Merge a selected time range from the original session media."
                )

                Text("Session ID: \(sessionId)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                Spacer()
            }
            .padding()
            .navigationTitle("Merge")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") {
                        dismiss()
                    }
                }
            }
        }
    }
}

private struct SessionMergeOptionCard: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .bold()
            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text("Execution wiring is planned next.")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.quaternary)
        .clipShape(.rect(cornerRadius: 16))
    }
}

#Preview {
    SessionMergeEntryView(sessionId: "example-session")
}
