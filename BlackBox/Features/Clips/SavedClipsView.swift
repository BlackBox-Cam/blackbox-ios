import SwiftUI

struct SavedClipsView: View {
    @State private var viewModel: SavedClipsViewModel
    @State private var clipPendingDeletion: EditedClip?
    let clipsLibraryRefreshController: ClipsLibraryRefreshController
    let onOpenClip: (EditedClip) -> Void
    let onShareClip: (ShareConfirmationItem) -> Void
    /// Opens the merge flow, which picks from drives as well as clips.
    let onMerge: () -> Void

    init(
        viewModel: SavedClipsViewModel,
        clipsLibraryRefreshController: ClipsLibraryRefreshController,
        onOpenClip: @escaping (EditedClip) -> Void = { _ in },
        onShareClip: @escaping (ShareConfirmationItem) -> Void = { _ in },
        onMerge: @escaping () -> Void = {}
    ) {
        _viewModel = State(wrappedValue: viewModel)
        self.clipsLibraryRefreshController = clipsLibraryRefreshController
        self.onOpenClip = onOpenClip
        self.onShareClip = onShareClip
        self.onMerge = onMerge
    }

    var body: some View {
        ScrollView {
            VStack(spacing: Spacing.s12) {
                ScreenHeader(title: "Clips", subtitle: viewModel.librarySummary) {
                    if isLoaded {
                        Button("Merge", systemImage: Icon.merge.systemName, action: onMerge)
                            .buttonStyle(.blackBox(.pillPrimary))
                            .accessibilityLabel("Merge drives and clips")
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
    var isLoaded: Bool {
        if case .loaded = viewModel.clips { return true }
        return false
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
                    isProtected: clip.isProtected == true,
                    onOpen: {
                        onOpenClip(clip)
                    },
                    onShare: {
                        onShareClip(viewModel.shareConfirmationItem(for: clip))
                    }
                )
                .contextMenu {
                    Button("Share", systemImage: Icon.share.systemName) {
                        onShareClip(viewModel.shareConfirmationItem(for: clip))
                    }

                    Button(
                        clip.isProtected == true ? "Remove protection" : "Protect clip",
                        systemImage: clip.isProtected == true ? "lock.open" : "lock"
                    ) {
                        Task { await viewModel.toggleProtection(for: clip) }
                    }

                    Button("Delete", systemImage: Icon.trash.systemName, role: .destructive) {
                        clipPendingDeletion = clip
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

/// One clip in the grid: its frame with the type and length over it, then its name, size and a
/// Share button.
private struct SavedClipCard: View {
    let title: String
    let thumbnail: UIImage?
    let formattedDuration: String
    let formattedFileSize: String
    let badgeTitle: String
    let isProtected: Bool
    let onOpen: () -> Void
    let onShare: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Button(action: onOpen) {
                VideoThumbnail(image: thumbnail, cornerRadius: 0)
                    .aspectRatio(16 / 10, contentMode: .fit)
                    .overlay(alignment: .topLeading) {
                        FootageBadge(text: isProtected ? "\(badgeTitle) · Protected" : badgeTitle)
                            .padding(Spacing.s8)
                    }
                    .overlay(alignment: .bottomTrailing) {
                        FootageBadge(text: formattedDuration, isNumeric: true)
                            .padding(Spacing.s8)
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(isProtected ? "Protected " : "")\(badgeTitle) clip, \(title), \(formattedDuration)")
            .accessibilityHint("Plays the clip")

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
            }
            .padding(.leading, Spacing.s12)
            .padding(.trailing, Spacing.s4)
            .padding(.vertical, Spacing.s4)
        }
        .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.lg))
        .clipShape(.rect(cornerRadius: Radius.lg))
    }
}
