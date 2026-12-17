import SwiftUI

/// Merge 2b · Trim a part: keep only the stretch of one part that should go into the merge.
/// The drive or clip itself never changes.
struct MergeTrimPartView: View {
    @State private var viewModel: MergePartTrimViewModel
    let onDone: (_ startSeconds: Double, _ endSeconds: Double) -> Void
    let onReset: () -> Void
    let onCancel: () -> Void

    init(
        viewModel: MergePartTrimViewModel,
        onDone: @escaping (_ startSeconds: Double, _ endSeconds: Double) -> Void,
        onReset: @escaping () -> Void,
        onCancel: @escaping () -> Void
    ) {
        _viewModel = State(wrappedValue: viewModel)
        self.onDone = onDone
        self.onReset = onReset
        self.onCancel = onCancel
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: Spacing.s20) {
                TrimPreview(
                    player: viewModel.previewPlayer,
                    isPlaying: viewModel.isPreviewPlaying,
                    onTogglePlayback: viewModel.togglePreviewPlayback
                )
                .overlay(alignment: .topLeading) {
                    HStack(spacing: Spacing.s6) {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(MergePartColor.fill(forPartAt: viewModel.partNumber - 1))
                            .frame(width: 10, height: 10)

                        Text(viewModel.badgeTitle)
                            .textStyle(.label, weight: .semibold)
                            .foregroundStyle(Palette.onFootage)
                    }
                    .padding(.horizontal, Spacing.s8)
                    .padding(.vertical, Spacing.s4)
                    .background(Palette.footageBadge, in: .rect(cornerRadius: Radius.xs))
                    .padding(Spacing.s10)
                    .accessibilityElement(children: .combine)
                }

                TrimTimelineView(
                    startFraction: $viewModel.startFraction,
                    endFraction: $viewModel.endFraction,
                    frames: viewModel.filmstripFrames,
                    minimumSelectionFraction: MergePartTrimViewModel.minimumSelectionFraction,
                    formattedStartTime: viewModel.formattedStart,
                    formattedEndTime: viewModel.formattedEnd,
                    hint: "Drag the handles to keep only the part you need"
                )
                .onChange(of: viewModel.startFraction) { _, fraction in
                    viewModel.showPreviewFrame(atFraction: fraction)
                }
                .onChange(of: viewModel.endFraction) { _, fraction in
                    viewModel.showPreviewFrame(atFraction: fraction)
                }

                Grid(horizontalSpacing: Spacing.s10) {
                    GridRow {
                        StatTile(label: "Start", value: viewModel.formattedStart, size: .regular)
                        StatTile(label: "End", value: viewModel.formattedEnd, size: .regular)
                        StatTile(label: "Keep", value: viewModel.formattedKept, size: .regular, isAccented: true)
                    }
                }

                Label {
                    Text("This only changes what goes into the merge. The original \(viewModel.part.source.kind == .drive ? "drive" : "clip") stays as it is.")
                } icon: {
                    Image(systemName: Icon.info.systemName)
                }
                .textStyle(.caption)
                .foregroundStyle(Palette.inkMuted)
                .lineSpacing(2)
                .frame(maxWidth: .infinity, alignment: .leading)

                Spacer(minLength: 0)

                VStack(spacing: Spacing.s10) {
                    Button("Done") {
                        viewModel.stopPreview()
                        onDone(viewModel.startSeconds, viewModel.endSeconds)
                    }
                    .buttonStyle(.blackBox(.primary))

                    Button("Reset to full length") {
                        viewModel.stopPreview()
                        onReset()
                    }
                    .buttonStyle(.blackBox(.ghost))
                }
            }
            .padding(.horizontal, Spacing.s20)
            .padding(.top, Spacing.s8)
            .padding(.bottom, Spacing.s16)
            .screenBackground()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        viewModel.stopPreview()
                        onCancel()
                    }
                    .buttonStyle(.blackBox(.ghost, fullWidth: false))
                }

                ToolbarItem(placement: .principal) {
                    VStack(spacing: 0) {
                        Text(viewModel.title)
                            .textStyle(.navTitle)
                            .foregroundStyle(Palette.ink)

                        Text(viewModel.part.source.title)
                            .textStyle(.label)
                            .foregroundStyle(Palette.inkMuted)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                }
            }
            .task {
                viewModel.onAppear()
            }
            .onDisappear {
                viewModel.stopPreview()
            }
        }
    }
}
