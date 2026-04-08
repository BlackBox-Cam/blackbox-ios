import SwiftUI

struct SessionMergeEntryView: View {
    @State private var viewModel: SessionMergeEntryViewModel
    @Environment(\.dismiss) private var dismiss

    init(viewModel: SessionMergeEntryViewModel) {
        _viewModel = State(wrappedValue: viewModel)
    }

    var body: some View {
        NavigationStack {
            Group {
                switch viewModel.loadState {
                case .idle, .loading:
                    ProgressView("Loading session…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                case .failed(let message):
                    ContentUnavailableView(
                        "Unable to Prepare Merge",
                        systemImage: "exclamationmark.triangle",
                        description: Text(message)
                    )
                case .loaded:
                    content
                }
            }
            .navigationTitle("Merge")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") {
                        dismiss()
                    }
                }
            }
            .alert("Merge Setup Failed", isPresented: errorIsPresented) {
                Button("OK") {
                    viewModel.dismissError()
                }
            } message: {
                Text(viewModel.errorMessage ?? "")
            }
            .task {
                viewModel.onAppear()
            }
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Choose whether this merge candidate should use the full session or a trimmed source range.")
                .foregroundStyle(.secondary)

            Picker("Merge Source", selection: $viewModel.selectionMode) {
                ForEach(SessionMergeEntryViewModel.MergeSelectionMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)

            if viewModel.selectionMode == .trimmedRange {
                SessionMergeRangePicker(
                    startFraction: $viewModel.startFraction,
                    endFraction: $viewModel.endFraction,
                    formattedStartTime: viewModel.formattedStartTime,
                    formattedEndTime: viewModel.formattedEndTime
                )
            }

            SessionMergeCandidateSummaryCard(
                summary: viewModel.selectedCandidateSummary,
                sourceChunkCount: viewModel.selectedCandidate?.sourceChunkIds.count ?? 0,
                sourceSessionCount: viewModel.selectedCandidate?.sourceSessionIds.count ?? 0
            )

            Text("This establishes the source-agnostic merge candidate. Export execution is wired in the next task.")
                .font(.caption)
                .foregroundStyle(.tertiary)

            Spacer()
        }
        .padding()
    }

    private var errorIsPresented: Binding<Bool> {
        Binding(
            get: { viewModel.errorMessage != nil },
            set: { isPresented in
                if !isPresented {
                    viewModel.dismissError()
                }
            }
        )
    }
}

private struct SessionMergeRangePicker: View {
    @Binding var startFraction: Double
    @Binding var endFraction: Double

    let formattedStartTime: String
    let formattedEndTime: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Trimmed Range")
                .bold()
            Text("Adjust the raw-session time range that will become the merge candidate.")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            VStack {
                VStack(alignment: .leading) {
                    Text("Start")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Slider(value: $startFraction, in: 0...max(endFraction - 0.01, 0.01))
                    Text(formattedStartTime)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading) {
                    Text("End")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Slider(value: $endFraction, in: min(startFraction + 0.01, 0.99)...1)
                    Text(formattedEndTime)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.quaternary)
        .clipShape(.rect(cornerRadius: 16))
    }
}

private struct SessionMergeCandidateSummaryCard: View {
    let summary: String
    let sourceChunkCount: Int
    let sourceSessionCount: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Current Candidate")
                .bold()
            Text(summary)
            Text("Source sessions: \(sourceSessionCount)")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("Source chunks: \(sourceChunkCount)")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.quaternary)
        .clipShape(.rect(cornerRadius: 16))
    }
}

#Preview {
    SessionMergeEntryView(
        viewModel: SessionMergeEntryViewModel(
            sessionId: "example-session",
            database: try! DatabaseManager()
        )
    )
}
