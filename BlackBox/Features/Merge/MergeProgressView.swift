import SwiftUI

/// Merge 3 · Merging: the ring, time left and each part ticked off as it's joined. Cancel goes
/// back to Review; when it's done, the new clip opens.
struct MergeProgressView: View {
    let viewModel: MergeFlowViewModel
    let onOpenClip: () -> Void

    var body: some View {
        VStack(spacing: Spacing.s16) {
            Spacer(minLength: 0)

            ProgressRing(
                progress: viewModel.mergeProgress,
                title: viewModel.progressHeading,
                detail: viewModel.progressDetail
            )

            VStack(spacing: Spacing.s8) {
                ForEach(Array(viewModel.parts.enumerated()), id: \.element.id) { index, part in
                    MergeProgressStepRow(
                        label: viewModel.progressLabel(for: part),
                        isDone: viewModel.isPartMerged(at: index)
                    )
                }
            }
            .frame(maxWidth: 300)
            .padding(.top, Spacing.s8)

            Spacer(minLength: 0)

            if isFinished {
                Button("Opening your clip…", action: onOpenClip)
                    .buttonStyle(.blackBox(.primary))
            } else {
                Text("Your new clip opens as soon as it’s ready.")
                    .textStyle(.caption)
                    .foregroundStyle(Palette.inkMuted)
                    .multilineTextAlignment(.center)

                Button("Cancel", action: viewModel.cancelMerge)
                    .buttonStyle(.blackBox(.secondary))
            }
        }
        .padding(.horizontal, Spacing.s20)
        .padding(.bottom, Spacing.s16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.surface.ignoresSafeArea())
    }

    private var isFinished: Bool {
        if case .finished = viewModel.phase { return true }
        return false
    }
}
