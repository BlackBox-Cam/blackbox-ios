import SwiftUI

struct SavedClipsView: View {
    @State private var viewModel: SavedClipsViewModel
    @State private var clipPendingDeletion: EditedClip?
    let clipsLibraryRefreshController: ClipsLibraryRefreshController
    let onOpenClip: (EditedClip) -> Void
    let onShareClip: (ShareConfirmationItem) -> Void

    init(
        viewModel: SavedClipsViewModel,
        clipsLibraryRefreshController: ClipsLibraryRefreshController,
        onOpenClip: @escaping (EditedClip) -> Void = { _ in },
        onShareClip: @escaping (ShareConfirmationItem) -> Void = { _ in }
    ) {
        _viewModel = State(wrappedValue: viewModel)
        self.clipsLibraryRefreshController = clipsLibraryRefreshController
        self.onOpenClip = onOpenClip
        self.onShareClip = onShareClip
    }

    var body: some View {
        ScrollView {
            VStack(spacing: Spacing.s12) {
                ScreenHeader(title: "Clips", subtitle: viewModel.librarySummary) {
                    if viewModel.isSelectingForMerge {
                        Button("Cancel") {
                            viewModel.cancelMergeSelection()
                        }
                        .buttonStyle(.blackBox(.pill))
                    } else if hasClips {
                        Button("Merge", systemImage: Icon.merge.systemName) {
                            viewModel.beginMergeSelection()
                        }
                        .buttonStyle(.blackBox(.pillPrimary))
                        .accessibilityLabel("Choose clips to merge")
                    }
                }

                switch viewModel.clips {
                case .idle, .loading:
                    ProgressView("Loading clips…")
                        .frame(maxWidth: .infinity, minHeight: 240)
                case .failed(let message):
                    ContentUnavailableView(
                        "Couldn't load your clips",
                        systemImage: Icon.warning.systemName,
                        description: Text(message)
                    )
                case .loaded(let clips):
                    if clips.isEmpty {
                        ContentUnavailableView(
                            "No clips yet",
                            systemImage: Icon.clips.systemName,
                            description: Text("Trimmed and merged clips will appear here.")
                        )
                    } else {
                        ChoiceSegmentedControl(
                            accessibilityLabel: "Show",
                            options: ClipFilter.allCases,
                            selection: $viewModel.clipFilter,
                            title: \.title
                        )

                        clipsGrid
                    }
                }
            }
            .padding(.horizontal, Spacing.s20)
            .padding(.top, Spacing.s8)
            .padding(.bottom, Spacing.s16)
        }
        .screenBackground()
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .bottom) {
            if viewModel.isSelectingForMerge {
                MergeSelectionBar(
                    title: viewModel.mergeButtonTitle,
                    canMerge: viewModel.canMerge,
                    onMerge: { viewModel.mergeSelectedClips() }
                )
            }
        }
        .overlay {
            if viewModel.isMerging {
                ZStack {
                    Palette.surface
                        .ignoresSafeArea()

                    ProgressRing(
                        progress: viewModel.mergeProgress,
                        title: "Merging \(viewModel.selectedClipIds.count.formatted(.number)) clips",
                        detail: "Your clips stay as they are"
                    )
                }
            }
        }
        .alert(viewModel.errorTitle, isPresented: errorIsPresented) {
            Button("OK") {
                viewModel.dismissError()
            }
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
        .alert(
            "Delete this clip?",
            isPresented: clipDeletionIsPresented,
            presenting: clipPendingDeletion
        ) { clip in
            Button("Delete", role: .destructive) {
                viewModel.deleteClip(clip)
            }
            Button("Cancel", role: .cancel) {
                clipPendingDeletion = nil
            }
        } message: { _ in
            Text("This deletes the clip. The drives it was made from are not affected.")
        }
        .task {
            viewModel.onAppear()
        }
        .task(id: clipsLibraryRefreshController.revision) {
            guard clipsLibraryRefreshController.revision > 0 else { return }
            viewModel.refresh()
        }
    }
}

#Preview {
    let clipsLibraryRefreshController = ClipsLibraryRefreshController()
    let database = try! DatabaseManager()

    NavigationStack {
        SavedClipsView(
            viewModel: SavedClipsViewModel(
                database: database,
                videoEditorService: VideoEditorService(),
                storageService: StorageService(database: database),
                clipsLibraryRefreshController: clipsLibraryRefreshController
            ),
            clipsLibraryRefreshController: clipsLibraryRefreshController,
            onOpenClip: { _ in },
            onShareClip: { _ in }
        )
    }
}

private extension SavedClipsView {
    var hasClips: Bool {
        guard case .loaded(let clips) = viewModel.clips else { return false }
        return !clips.isEmpty
    }

    var clipsGrid: some View {
        LazyVGrid(
            columns: [GridItem(.flexible(), spacing: Spacing.s12), GridItem(.flexible(), spacing: Spacing.s12)],
            spacing: Spacing.s12
        ) {
            ForEach(viewModel.filteredClips) { clip in
                SavedClipCard(
                    title: DisplayFormatting.dayAndTime(clip.createdAt),
                    thumbnail: viewModel.thumbnail(for: clip.id),
                    formattedDuration: viewModel.formattedDuration(for: clip),
                    formattedFileSize: viewModel.formattedFileSize(for: clip),
                    badgeTitle: viewModel.badgeTitle(for: clip),
                    isSelectingForMerge: viewModel.isSelectingForMerge,
                    isSelected: viewModel.selectedClipIds.contains(clip.id),
                    onOpen: {
                        if viewModel.isSelectingForMerge {
                            viewModel.toggleSelection(clipId: clip.id)
                        } else {
                            onOpenClip(clip)
                        }
                    },
                    onShare: {
                        onShareClip(viewModel.shareConfirmationItem(for: clip))
                    }
                )
                .contextMenu {
                    if !viewModel.isSelectingForMerge {
                        Button("Share", systemImage: Icon.share.systemName) {
                            onShareClip(viewModel.shareConfirmationItem(for: clip))
                        }

                        Button("Delete", systemImage: Icon.trash.systemName, role: .destructive) {
                            clipPendingDeletion = clip
                        }
                    }
                }
            }
        }
    }

    var errorIsPresented: Binding<Bool> {
        Binding(
            get: { viewModel.errorMessage != nil },
            set: { isPresented in
                if !isPresented {
                    viewModel.dismissError()
                }
            }
        )
    }

    var clipDeletionIsPresented: Binding<Bool> {
        Binding(
            get: { clipPendingDeletion != nil },
            set: { isPresented in
                if !isPresented {
                    clipPendingDeletion = nil
                }
            }
        )
    }
}

/// Bottom bar while choosing clips to merge. A disabled Merge keeps its place and says why.
private struct MergeSelectionBar: View {
    let title: String
    let canMerge: Bool
    let onMerge: () -> Void

    var body: some View {
        VStack(spacing: Spacing.s8) {
            if !canMerge {
                Text("Pick at least 2 to merge")
                    .textStyle(.label, weight: .medium)
                    .foregroundStyle(Palette.inkMuted)
            }

            Button(title, systemImage: Icon.merge.systemName, action: onMerge)
                .buttonStyle(.blackBox(.primary))
                .disabled(!canMerge)
        }
        .padding(.horizontal, Spacing.s20)
        .padding(.vertical, Spacing.s12)
        .background(Palette.surface)
    }
}

/// One clip in the grid: its frame with the type and length over it, then its name, size and a
/// Share button. While choosing clips to merge, a tap selects it instead of opening it.
private struct SavedClipCard: View {
    let title: String
    let thumbnail: UIImage?
    let formattedDuration: String
    let formattedFileSize: String
    let badgeTitle: String
    let isSelectingForMerge: Bool
    let isSelected: Bool
    let onOpen: () -> Void
    let onShare: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Button(action: onOpen) {
                VideoThumbnail(image: thumbnail, cornerRadius: 0)
                    .aspectRatio(16 / 10, contentMode: .fit)
                    .overlay(alignment: .topLeading) {
                        FootageBadge(text: badgeTitle)
                            .padding(Spacing.s8)
                    }
                    .overlay(alignment: .bottomTrailing) {
                        FootageBadge(text: formattedDuration, isNumeric: true)
                            .padding(Spacing.s8)
                    }
                    .overlay(alignment: .topTrailing) {
                        if isSelectingForMerge {
                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 22, weight: .semibold))
                                .foregroundStyle(isSelected ? Palette.accent : Palette.onFootage)
                                .padding(Spacing.s6)
                                .accessibilityHidden(true)
                        }
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(badgeTitle) clip, \(title), \(formattedDuration)")
            .accessibilityHint(isSelectingForMerge ? "Selects this clip to merge" : "Plays the clip")
            .accessibilityAddTraits(isSelected ? .isSelected : [])

            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .textStyle(.caption, weight: .semibold)
                        .foregroundStyle(Palette.ink)

                    Text(formattedFileSize)
                        .textStyle(.numericLabel)
                        .foregroundStyle(Palette.inkMuted)
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)

                Button("Share clip", systemImage: Icon.share.systemName, action: onShare)
                    .buttonStyle(.icon)
                    .accessibilityLabel("Share clip")
                    .disabled(isSelectingForMerge)
            }
            .padding(.leading, Spacing.s12)
            .padding(.trailing, Spacing.s4)
            .padding(.vertical, Spacing.s4)
        }
        .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
        .clipShape(.rect(cornerRadius: Radius.lg))
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: Radius.lg)
                    .strokeBorder(Palette.accent, lineWidth: 2)
            }
        }
    }
}
