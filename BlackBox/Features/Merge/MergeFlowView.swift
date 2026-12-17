import SwiftUI

/// The merge flow, full screen over the app: Choose → Review (→ Trim a part) → Merging, then
/// it hands the new clip back to open.
struct MergeFlowView: View {
    @State private var viewModel: MergeFlowViewModel
    @State private var hasOpenedClip = false
    let onClose: () -> Void
    let onOpenClip: (_ clipId: String, _ summary: MergedClipSummary) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        viewModel: MergeFlowViewModel,
        onClose: @escaping () -> Void,
        onOpenClip: @escaping (_ clipId: String, _ summary: MergedClipSummary) -> Void
    ) {
        _viewModel = State(wrappedValue: viewModel)
        self.onClose = onClose
        self.onOpenClip = onOpenClip
    }

    var body: some View {
        NavigationStack(path: $viewModel.path) {
            MergeSelectView(viewModel: viewModel, onClose: close)
                .navigationDestination(for: MergeFlowStep.self) { step in
                    switch step {
                    case .review:
                        MergeReviewView(viewModel: viewModel)
                    }
                }
        }
        .overlay {
            if viewModel.phase != .editing {
                MergeProgressView(viewModel: viewModel, onOpenClip: openClip)
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: viewModel.phase)
        .sheet(item: $viewModel.trimmingPart) { trimViewModel in
            MergeTrimPartView(
                viewModel: trimViewModel,
                onDone: { start, end in
                    viewModel.applyTrim(partId: trimViewModel.part.id, start: start, end: end)
                },
                onReset: {
                    viewModel.resetTrim(partId: trimViewModel.part.id)
                },
                onCancel: {
                    viewModel.trimmingPart = nil
                }
            )
        }
        .alert(viewModel.errorTitle, isPresented: errorIsPresented) {
            Button("OK") {
                viewModel.dismissError()
            }
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
        .task {
            viewModel.onAppear()
        }
        .task(id: viewModel.phase) {
            // "Opening your clip…" stays a moment so the finished state can be read.
            guard case .finished = viewModel.phase else { return }
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled else { return }
            openClip()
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

    private func close() {
        viewModel.leaveReview()
        onClose()
    }

    private func openClip() {
        guard !hasOpenedClip, case .finished(let clipId, let summary) = viewModel.phase else { return }
        hasOpenedClip = true
        onOpenClip(clipId, summary)
    }
}
