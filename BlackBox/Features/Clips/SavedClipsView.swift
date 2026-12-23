import SwiftUI

struct SavedClipsView: View {
    @State private var viewModel: SavedClipsViewModel
    @State private var clipPendingDeletion: EditedClip?
    let clipsLibraryRefreshController: ClipsLibraryRefreshController
    let onOpenClip: (EditedClip) -> Void
    let onShareClip: (ShareConfirmationItem) -> Void
    /// Opens the merge flow, which picks from drives as well as clips.
    let onMerge: () -> Void
    let keptClipsRequest: Int

    init(
        viewModel: SavedClipsViewModel,
        clipsLibraryRefreshController: ClipsLibraryRefreshController,
        onOpenClip: @escaping (EditedClip) -> Void = { _ in },
        onShareClip: @escaping (ShareConfirmationItem) -> Void = { _ in },
        onMerge: @escaping () -> Void = {},
        keptClipsRequest: Int = 0
    ) {
        _viewModel = State(wrappedValue: viewModel)
        self.clipsLibraryRefreshController = clipsLibraryRefreshController
        self.onOpenClip = onOpenClip
        self.onShareClip = onShareClip
        self.onMerge = onMerge
        self.keptClipsRequest = keptClipsRequest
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

                        if let keptSummary = viewModel.keptSummary {
                            HStack(alignment: .top, spacing: Spacing.s10) {
                                Image(systemName: "lock.fill")
                                    .font(.system(size: 13, weight: .semibold))
                                    .padding(.top, 2)
                                    .accessibilityHidden(true)
                                Text("\(Text(keptSummary).foregroundStyle(Palette.ink).fontWeight(.semibold)) Automatic cleanup never deletes them.")
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .textStyle(.caption)
                            .foregroundStyle(Palette.inkMuted)
                            .lineSpacing(2)
                            .padding(.vertical, Spacing.s10)
                            .padding(.horizontal, Spacing.s14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.md))
                        }

                        if viewModel.filteredClips.isEmpty {
                            Text(viewModel.clipFilter == .kept
                                 ? "No kept clips. Keep a clip from a moment, or turn on Kept in a clip's player."
                                 : "No clips match this filter.")
                                .textStyle(.caption)
                                .foregroundStyle(Palette.inkMuted)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity, minHeight: 160)
                        } else {
                            clipsGrid
                        }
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
        .onChange(of: keptClipsRequest, initial: true) { _, request in
            if request > 0 { viewModel.clipFilter = .kept }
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
                    title: Self.title(for: clip),
                    subtitle: Self.subtitle(for: clip, size: viewModel.formattedFileSize(for: clip)),
                    thumbnail: viewModel.thumbnail(for: clip.id),
                    formattedDuration: viewModel.formattedDuration(for: clip),
                    badgeTitle: viewModel.badgeTitle(for: clip),
                    isProtected: clip.isProtected == true,
                    onOpen: {
                        onOpenClip(clip)
                    }
                )
                .contextMenu {
                    Button("Share", systemImage: Icon.share.systemName) {
                        onShareClip(viewModel.shareConfirmationItem(for: clip))
                    }

                    Button(
                        clip.isProtected == true ? "Stop keeping" : "Keep clip",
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

    /// A camera view's clip is named by its view ("Rear only"); others by when they were made.
    static func title(for clip: EditedClip) -> String {
        if let role = clip.sourceRole, role != .single { return role.title }
        return DisplayFormatting.dayAndTime(clip.createdAt)
    }

    /// "Today · 46 MB" under a view's name, or just the size under a date.
    static func subtitle(for clip: EditedClip, size: String) -> String {
        if let role = clip.sourceRole, role != .single {
            return "\(DisplayFormatting.dayLabel(clip.createdAt)) · \(size)"
        }
        return size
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

/// One clip in the grid: its frame with "Kept", "Trimmed" or "Merged", a lock when kept and
/// the length over it, then its name and size.
private struct SavedClipCard: View {
    let title: String
    let subtitle: String
    let thumbnail: UIImage?
    let formattedDuration: String
    let badgeTitle: String
    let isProtected: Bool
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 0) {
                VideoThumbnail(image: thumbnail, cornerRadius: 0)
                    .frame(height: 96)
                    .frame(maxWidth: .infinity)
                    .clipped()
                    .overlay(alignment: .topLeading) {
                        FootageBadge(text: isProtected ? "Kept" : badgeTitle)
                            .padding(Spacing.s8)
                    }
                    .overlay(alignment: .topTrailing) {
                        if isProtected {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 26, height: 26)
                                .background(Color.black.opacity(0.72), in: .circle)
                                .padding(Spacing.s8)
                        }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        FootageBadge(text: formattedDuration, isNumeric: true)
                            .padding(Spacing.s8)
                    }

                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.custom(FontName.numericSemiBold, size: 14, relativeTo: .subheadline))
                        .foregroundStyle(Palette.ink)
                    Text(subtitle)
                        .textStyle(.numericLabel)
                        .foregroundStyle(Palette.inkMuted)
                }
                .lineLimit(1)
                .padding(.top, Spacing.s8)
                .padding(.bottom, Spacing.s10)
                .padding(.horizontal, Spacing.s12)
            }
            .background(Palette.surfaceRaised)
            .clipShape(.rect(cornerRadius: Radius.lg))
            .contentShape(.rect(cornerRadius: Radius.lg))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(isProtected ? "Kept" : badgeTitle) clip, \(title), \(subtitle), \(formattedDuration)")
        .accessibilityHint("Plays the clip. Touch and hold for Share, Keep and Delete.")
        .accessibilityAddTraits(.isButton)
    }
}
