import SwiftUI

/// Merge 1 · Choose: drives and clips, newest first. Tap them in the order they should play;
/// the number on each row is its place in the merge.
struct MergeSelectView: View {
    @Bindable var viewModel: MergeFlowViewModel
    let onClose: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: Spacing.s12) {
                MergeFlowHeader(
                    title: "Merge videos",
                    subtitle: "Tap 2 or more, in the order you want them",
                    backLabel: "Close",
                    onBack: onClose
                )

                switch viewModel.sources {
                case .idle, .loading:
                    ProgressView("Loading drives and clips…")
                        .frame(maxWidth: .infinity, minHeight: 240)
                case .failed(let message):
                    ContentUnavailableView(
                        "Couldn't load your videos",
                        systemImage: Icon.warning.systemName,
                        description: Text(message)
                    )
                case .loaded:
                    if viewModel.hasNoSources {
                        ContentUnavailableView(
                            "Nothing to merge yet",
                            systemImage: Icon.merge.systemName,
                            description: Text("Your drives and clips will appear here.")
                        )
                    } else {
                        ChoiceSegmentedControl(
                            accessibilityLabel: "Show",
                            options: MergeSourceFilter.allCases,
                            selection: $viewModel.filter,
                            title: \.title
                        )

                        sourceList
                    }
                }
            }
            .padding(.horizontal, Spacing.s20)
            .padding(.top, Spacing.s8)
            .padding(.bottom, Spacing.s16)
        }
        .screenBackground()
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if case .loaded = viewModel.sources, !viewModel.hasNoSources {
                MergeSelectionFooter(
                    countLabel: viewModel.selectionCountLabel,
                    totalLabel: viewModel.selectionTotalLabel,
                    canReview: viewModel.canReview,
                    isPreparing: viewModel.isPreparingReview,
                    onReview: viewModel.goToReview
                )
            }
        }
    }

    private var sourceList: some View {
        LazyVStack(spacing: Spacing.s8) {
            ForEach(viewModel.filteredSources) { source in
                let order = viewModel.selectionOrder(of: source)

                Button {
                    viewModel.toggleSelection(source)
                } label: {
                    MediaRow(
                        title: source.title,
                        subtitle: viewModel.subtitle(for: source),
                        thumbnail: viewModel.thumbnail(for: source),
                        isSelected: order != nil
                    ) {
                        MergeOrderBadge(order: order)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(source.title), \(viewModel.subtitle(for: source))")
                .accessibilityValue(order.map { "Part \($0.formatted(.number))" } ?? "")
                .accessibilityHint(order == nil ? "Adds it to the merge" : "Takes it out of the merge")
                .accessibilityAddTraits(order != nil ? .isSelected : [])
                .task {
                    await viewModel.loadThumbnail(for: source)
                }
            }
        }
    }
}
