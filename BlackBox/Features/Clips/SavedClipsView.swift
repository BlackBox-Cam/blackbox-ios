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
        Group {
            switch viewModel.clips {
            case .idle, .loading:
                ProgressView("Loading clips…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failed(let message):
                ContentUnavailableView(
                    "Unable to Load Clips",
                    systemImage: "exclamationmark.triangle",
                    description: Text(message)
                )
            case .loaded(let clips):
                if clips.isEmpty {
                    ContentUnavailableView(
                        "No Saved Clips",
                        systemImage: "film.stack",
                        description: Text("Trimmed and merged clips will appear here.")
                    )
                } else {
                    List(clips) { clip in
                        SavedClipRow(
                            clip: clip,
                            thumbnail: viewModel.thumbnail(for: clip.id),
                            formattedDuration: viewModel.formattedDuration(for: clip),
                            formattedFileSize: viewModel.formattedFileSize(for: clip),
                            badgeTitle: viewModel.badgeTitle(for: clip),
                            isSelectingForMerge: viewModel.isSelectingForMerge,
                            isSelected: viewModel.selectedClipIds.contains(clip.id),
                            onTap: {
                                if viewModel.isSelectingForMerge {
                                    viewModel.toggleSelection(clipId: clip.id)
                                    return
                                }

                                onOpenClip(clip)
                            }
                        )
                        .listRowSeparator(.visible)
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            if !viewModel.isSelectingForMerge {
                                Button("Delete", systemImage: "trash") {
                                    clipPendingDeletion = clip
                                }
                                .tint(.red)
                                
                                Button("Share", systemImage: "square.and.arrow.up") {
                                    onShareClip(viewModel.shareConfirmationItem(for: clip))
                                }
                            }
                        }
                        .contextMenu {
                            Button("Share", systemImage: "square.and.arrow.up") {
                                onShareClip(viewModel.shareConfirmationItem(for: clip))
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
        }
        .navigationTitle("Clips")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if viewModel.isSelectingForMerge {
                    Button("Cancel") {
                        viewModel.cancelMergeSelection()
                    }
                    .minimumTouchTarget()
                } else {
                    Button("Merge", systemImage: "square.stack.3d.down.right") {
                        viewModel.beginMergeSelection()
                    }
                    .minimumTouchTarget()
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if viewModel.isSelectingForMerge {
                mergeActionBar
            }
        }
        .overlay {
            if viewModel.isMerging {
                mergeProgressOverlay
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
            "Delete Clip?",
            isPresented: clipDeletionIsPresented,
            presenting: clipPendingDeletion
        ) { clip in
            Button("Delete", role: .destructive) {
                viewModel.deleteClip(clip)
            }
            Button("Cancel", role: .cancel) {
                clipPendingDeletion = nil
            }
        } message: { clip in
            Text("This removes the clip file, cached thumbnail, and saved metadata for \(viewModel.badgeTitle(for: clip).lowercased()) clip playback.")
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
    var mergeActionBar: some View {
        VStack {
            Button(viewModel.mergeButtonTitle) {
                viewModel.mergeSelectedClips()
            }
            .minimumTouchTarget(height: TouchTarget.minimum)
            .buttonStyle(.borderedProminent)
            .disabled(!viewModel.canMerge)
            .frame(maxWidth: .infinity)
        }
        .padding()
        .background(.regularMaterial)
    }

    var mergeProgressOverlay: some View {
        ZStack {
            Color.black.opacity(0.35)
                .ignoresSafeArea()

            VStack {
                ProgressView(value: viewModel.mergeProgress)
                    .progressViewStyle(.linear)
                Text("Merging clips… \(viewModel.formattedMergeProgress)")
                    .foregroundStyle(.secondary)
            }
            .padding()
            .background(.regularMaterial)
            .clipShape(.rect(cornerRadius: 16))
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

private struct SavedClipRow: View {
    let clip: EditedClip
    let thumbnail: UIImage?
    let formattedDuration: String
    let formattedFileSize: String
    let badgeTitle: String
    let isSelectingForMerge: Bool
    let isSelected: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack {
                thumbnailView

                VStack(alignment: .leading) {
                    HStack {
                        Text(clip.createdAt.formatted(date: .abbreviated, time: .shortened))
                            .foregroundStyle(.primary)

                        Text(badgeTitle)
                            .font(.caption.bold())
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(.quaternary)
                            .clipShape(.capsule)
                    }

                    HStack {
                        Text(formattedDuration)
                        Text(formattedFileSize)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Spacer()

                if isSelectingForMerge {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                        .accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }

    @ViewBuilder
    private var thumbnailView: some View {
        Group {
            if let thumbnail {
                Image(uiImage: thumbnail)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(.quaternary)
                    Image(systemName: "film")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: 96, height: 54)
        .clipShape(.rect(cornerRadius: 12))
        .accessibilityHidden(true)
    }

    private var accessibilityLabel: String {
        if isSelectingForMerge {
            return isSelected ? "Deselect clip" : "Select clip"
        }

        return "\(badgeTitle) clip"
    }
}
