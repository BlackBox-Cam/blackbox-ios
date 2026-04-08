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
            .overlay {
                if viewModel.isMerging {
                    mergeProgressOverlay
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") {
                        dismiss()
                    }
                    .minimumTouchTarget()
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
            .onChange(of: viewModel.mergedClipId) { _, newValue in
                if newValue != nil {
                    dismiss()
                }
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

            savedClipsSection

            Button("Merge Media", systemImage: "square.stack.3d.down.right") {
                viewModel.executeMerge()
            }
            .minimumTouchTarget(height: TouchTarget.minimum)
            .buttonStyle(.borderedProminent)
            .disabled(!viewModel.canExecuteMerge)

            Text("This merge candidate can be exported on its own or combined with selected saved clips.")
                .font(.caption)
                .foregroundStyle(.tertiary)

            Spacer()
        }
        .padding()
    }

    @ViewBuilder
    private var savedClipsSection: some View {
        switch viewModel.savedClipsState {
        case .idle, .loading:
            ProgressView("Loading saved clips…")
        case .failed(let message):
            Text(message)
                .font(.caption)
                .foregroundStyle(.secondary)
        case .loaded(let clips):
            VStack(alignment: .leading, spacing: 8) {
                Text("Add Saved Clips")
                    .bold()

                if clips.isEmpty {
                    Text("No saved clips available to combine with this raw-session candidate.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(clips) { clip in
                        Button {
                            viewModel.toggleSavedClipSelection(clip.id)
                        } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(clip.createdAt.formatted(date: .abbreviated, time: .shortened))
                                        .foregroundStyle(.primary)
                                    Text("\(clip.clipType.capitalized) • \(format(duration: clip.durationSeconds))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }

                                Spacer()

                                Image(systemName: viewModel.selectedSavedClipIds.contains(clip.id) ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(
                                        viewModel.selectedSavedClipIds.contains(clip.id)
                                        ? AnyShapeStyle(.tint)
                                        : AnyShapeStyle(.secondary)
                                    )
                                    .accessibilityHidden(true)
                            }
                            .frame(maxWidth: .infinity, minHeight: TouchTarget.minimum, alignment: .leading)
                            .padding()
                            .background(.quaternary)
                            .clipShape(.rect(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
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

    private var mergeProgressOverlay: some View {
        ZStack {
            Color.black.opacity(0.35)
                .ignoresSafeArea()

            VStack {
                ProgressView(value: viewModel.mergeProgress)
                    .progressViewStyle(.linear)
                Text("Merging media… \(viewModel.formattedMergeProgress)")
                    .foregroundStyle(.secondary)
            }
            .padding()
            .background(.regularMaterial)
            .clipShape(.rect(cornerRadius: 16))
        }
    }

    private func format(duration: Double) -> String {
        let totalSeconds = max(Int(duration.rounded(.down)), 0)
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60

        if hours > 0 {
            return "\(hours):\(minutes.formatted(.number.precision(.integerLength(2)))):\(seconds.formatted(.number.precision(.integerLength(2))))"
        }

        return "\(minutes):\(seconds.formatted(.number.precision(.integerLength(2))))"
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
    let clipsLibraryRefreshController = ClipsLibraryRefreshController()

    SessionMergeEntryView(
        viewModel: SessionMergeEntryViewModel(
            sessionId: "example-session",
            database: try! DatabaseManager(),
            videoEditorService: VideoEditorService(),
            clipsLibraryRefreshController: clipsLibraryRefreshController
        )
    )
}
