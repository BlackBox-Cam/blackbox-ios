import SwiftUI

/// Merge 2 · Review: watch the parts joined, reorder, trim or remove them, then merge.
struct MergeReviewView: View {
    @Bindable var viewModel: MergeFlowViewModel

    /// The part being dragged by its handle, and how far.
    @State private var draggedPartId: String?
    @State private var dragOffset: CGFloat = 0

    /// Row height plus the gap between rows: one step in the order.
    private let rowPitch: CGFloat = 60 + Spacing.s8

    var body: some View {
        ScrollView {
            VStack(spacing: Spacing.s14) {
                MergeFlowHeader(
                    title: "Review merge",
                    subtitle: "Watch it through, trim any part, then merge",
                    backLabel: "Back to selection",
                    onBack: goBack
                )

                MergeReviewPreviewView(
                    player: viewModel.preview.player,
                    isReady: viewModel.preview.isReady,
                    isPlaying: viewModel.preview.isPlaying,
                    badge: viewModel.previewBadge,
                    onTogglePlayback: viewModel.preview.togglePlayback
                )

                MergeReviewTimeline(
                    blocks: timelineBlocks,
                    progress: viewModel.preview.progressFraction,
                    position: viewModel.formattedPreviewPosition,
                    total: viewModel.formattedTotalKept,
                    onSeek: viewModel.preview.seek(toFraction:)
                )

                partsSection

                Label {
                    Text(viewModel.reviewNote)
                } icon: {
                    Image(systemName: Icon.check.systemName)
                        .fontWeight(.bold)
                }
                .textStyle(.caption, weight: .semibold)
                .foregroundStyle(Palette.accent)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Spacing.s14)
                .padding(.vertical, Spacing.s12)
                .background(Palette.accentSoft, in: .rect(cornerRadius: 16))
            }
            .padding(.horizontal, Spacing.s20)
            .padding(.top, Spacing.s8)
            .padding(.bottom, Spacing.s16)
        }
        .screenBackground()
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: Spacing.s8) {
                if viewModel.parts.count < 2 {
                    Text("Go back and pick at least 2 to merge")
                        .textStyle(.label, weight: .medium)
                        .foregroundStyle(Palette.inkMuted)
                }

                Button(action: viewModel.startMerge) {
                    HStack(spacing: Spacing.s8) {
                        Text(viewModel.mergeButtonTitle)
                        Text("· \(viewModel.formattedTotalKept)")
                            .textStyle(.numericLabel, weight: .medium)
                            .opacity(0.8)
                    }
                }
                .buttonStyle(.blackBox(.primary))
                .disabled(!viewModel.canMerge)
            }
            .padding(.horizontal, Spacing.s20)
            .padding(.vertical, Spacing.s12)
            .background(Palette.surface)
        }
    }

    private var partsSection: some View {
        VStack(spacing: Spacing.s8) {
            HStack(alignment: .firstTextBaseline) {
                Text("Parts")
                    .textStyle(.bodyStrong)
                    .foregroundStyle(Palette.ink)
                    .accessibilityAddTraits(.isHeader)

                Spacer()

                Text("Drag to reorder")
                    .textStyle(.label)
                    .foregroundStyle(Palette.inkMuted)
                    .accessibilityHidden(true)
            }

            ForEach(Array(viewModel.parts.enumerated()), id: \.element.id) { index, part in
                let isDragged = draggedPartId == part.id

                MergePartRow(
                    number: index + 1,
                    title: part.source.title,
                    detail: viewModel.detail(for: part),
                    isTrimmed: part.isTrimmed,
                    onTrim: { viewModel.beginTrimming(part) },
                    onRemove: { viewModel.removePart(part) },
                    onMoveUp: index > 0 ? { viewModel.movePart(from: index, to: index - 1) } : nil,
                    onMoveDown: index < viewModel.parts.count - 1 ? { viewModel.movePart(from: index, to: index + 1) } : nil
                )
                .offset(y: isDragged ? dragOffset : 0)
                .zIndex(isDragged ? 1 : 0)
                .shadow(color: .black.opacity(isDragged ? 0.25 : 0), radius: 8, y: 4)
                .overlay(alignment: .leading) {
                    // The handle's touch area: the first 44pt of the row.
                    Color.clear
                        .frame(width: Metrics.touch, height: 60)
                        .contentShape(.rect)
                        .offset(y: isDragged ? dragOffset : 0)
                        .gesture(reorderGesture(for: part, at: index))
                        .accessibilityHidden(true)
                }
            }
        }
        .animation(.snappy, value: viewModel.parts.map(\.id))
    }

    private var timelineBlocks: [MergeReviewTimeline.Block] {
        zip(viewModel.parts, viewModel.partFractions).enumerated().map { index, pair in
            MergeReviewTimeline.Block(
                id: pair.0.id,
                number: index + 1,
                fraction: pair.1,
                isTrimmed: pair.0.isTrimmed
            )
        }
    }

    private func reorderGesture(for part: MergePart, at index: Int) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .onChanged { value in
                draggedPartId = part.id
                dragOffset = value.translation.height
            }
            .onEnded { value in
                let steps = Int((value.translation.height / rowPitch).rounded())
                draggedPartId = nil
                dragOffset = 0
                viewModel.movePart(from: index, to: index + steps)
            }
    }

    private func goBack() {
        viewModel.leaveReview()
        viewModel.path.removeAll()
    }
}
