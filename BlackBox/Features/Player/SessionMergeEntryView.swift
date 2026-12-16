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
                    ProgressView("Loading drive…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                case .failed(let message):
                    ContentUnavailableView(
                        "Couldn't prepare the merge",
                        systemImage: Icon.warning.systemName,
                        description: Text(message)
                    )
                case .loaded:
                    content
                }
            }
            .screenBackground()
            .navigationTitle("Merge")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .buttonStyle(.blackBox(.ghost, fullWidth: false))
                        .disabled(viewModel.isMerging)
                }
            }
            .overlay {
                if viewModel.isMerging {
                    ZStack {
                        Palette.surface
                            .ignoresSafeArea()

                        ProgressRing(
                            progress: viewModel.mergeProgress,
                            title: "Merging",
                            detail: "Your drive and clips stay as they are"
                        )
                    }
                }
            }
            .alert("Couldn't merge", isPresented: errorIsPresented) {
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
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.s14) {
                Text("Use the whole drive or just part of it, then add any clips to join after it.")
                    .textStyle(.caption)
                    .foregroundStyle(Palette.inkMuted)

                ChoiceSegmentedControl(
                    accessibilityLabel: "Part of the drive to use",
                    options: SessionMergeEntryViewModel.MergeSelectionMode.allCases,
                    selection: $viewModel.selectionMode,
                    title: \.title
                )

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
                    sourceSessionCount: viewModel.selectedCandidate?.sourceSessionIds.count ?? 0
                )

                savedClipsSection
            }
            .padding(.horizontal, Spacing.s20)
            .padding(.top, Spacing.s8)
            .padding(.bottom, Spacing.s16)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button("Merge", systemImage: Icon.merge.systemName) {
                viewModel.executeMerge()
            }
            .buttonStyle(.blackBox(.primary))
            .disabled(!viewModel.canExecuteMerge)
            .padding(.horizontal, Spacing.s20)
            .padding(.vertical, Spacing.s12)
            .background(Palette.surface)
        }
    }

    @ViewBuilder
    private var savedClipsSection: some View {
        VStack(alignment: .leading, spacing: Spacing.s8) {
            SectionLabel(text: "Add clips")

            switch viewModel.savedClipsState {
            case .idle, .loading:
                ProgressView("Loading clips…")
                    .frame(maxWidth: .infinity)
            case .failed(let message):
                Text(message)
                    .textStyle(.caption)
                    .foregroundStyle(Palette.inkMuted)
            case .loaded(let clips):
                if clips.isEmpty {
                    Text("You have no clips to add yet.")
                        .textStyle(.caption)
                        .foregroundStyle(Palette.inkMuted)
                } else {
                    ForEach(clips) { clip in
                        let isSelected = viewModel.selectedSavedClipIds.contains(clip.id)

                        Button {
                            viewModel.toggleSavedClipSelection(clip.id)
                        } label: {
                            MediaRow(
                                title: DisplayFormatting.dayAndTime(clip.createdAt),
                                subtitle: "\(clip.clipType == "merged" ? "Merged" : "Trimmed") · \(format(duration: clip.durationSeconds))",
                                isSelected: isSelected
                            ) {
                                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 22, weight: .semibold))
                                    .foregroundStyle(isSelected ? Palette.accent : Palette.inkMuted)
                                    .accessibilityHidden(true)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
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

/// Start and end of the part of the drive to use, on a `surfaceRaised` card.
private struct SessionMergeRangePicker: View {
    @Binding var startFraction: Double
    @Binding var endFraction: Double

    let formattedStartTime: String
    let formattedEndTime: String

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s12) {
            RangeSliderRow(
                label: "Start",
                value: $startFraction,
                range: 0...max(endFraction - 0.01, 0.01),
                formattedValue: formattedStartTime
            )

            RangeSliderRow(
                label: "End",
                value: $endFraction,
                range: min(startFraction + 0.01, 0.99)...1,
                formattedValue: formattedEndTime
            )
        }
        .cardStyle()
    }
}

private struct RangeSliderRow: View {
    let label: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let formattedValue: String

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s4) {
            HStack {
                Text(label)
                    .textStyle(.label)
                    .foregroundStyle(Palette.inkMuted)

                Spacer()

                Text(formattedValue)
                    .textStyle(.numericLabel, weight: .semibold)
                    .foregroundStyle(Palette.ink)
            }

            Slider(value: $value, in: range)
                .tint(Palette.accent)
                .accessibilityLabel(label)
                .accessibilityValue(formattedValue)
        }
    }
}

/// What will be merged, in plain words.
private struct SessionMergeCandidateSummaryCard: View {
    let summary: String
    let sourceSessionCount: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Part to merge")
                .textStyle(.label)
                .foregroundStyle(Palette.inkMuted)

            Text(summary)
                .textStyle(.bodyStrong)
                .foregroundStyle(Palette.ink)

            Text("From \(sourceSessionCount.formatted(.number)) \(sourceSessionCount == 1 ? "drive" : "drives")")
                .textStyle(.caption)
                .foregroundStyle(Palette.inkMuted)
        }
        .cardStyle()
        .accessibilityElement(children: .combine)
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
