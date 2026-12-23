internal import AVFoundation
import SwiftUI
import UIKit

struct TrimView: View {
    @State private var viewModel: TrimViewModel
    @Environment(\.dismiss) private var dismiss
    let onSavedBookmark: ((String) -> Void)?

    private let minimumSelectionFraction: Double = 0.01

    init(viewModel: TrimViewModel, onSavedBookmark: ((String) -> Void)? = nil) {
        _viewModel = State(wrappedValue: viewModel)
        self.onSavedBookmark = onSavedBookmark
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: viewModel.isBookmarkClip ? Spacing.s12 : Spacing.s20) {
                TrimPreview(
                    player: viewModel.previewPlayer,
                    isPlaying: viewModel.isPreviewPlaying,
                    onTogglePlayback: viewModel.togglePreviewPlayback
                )

                if viewModel.isBookmarkClip, viewModel.usesDualCamera {
                    ChoiceSegmentedControl(
                        accessibilityLabel: "Camera view",
                        options: [TripVideoRole.rear, .front, .combined],
                        selection: Binding(get: { viewModel.role }, set: { viewModel.selectRole($0) })
                    ) { $0.title }
                    .disabled(viewModel.isExporting)
                }

                VStack(spacing: Spacing.s6) {
                    TrimTimelineView(
                        startFraction: $viewModel.startFraction,
                        endFraction: $viewModel.endFraction,
                        frames: viewModel.filmstripFrames,
                        minimumSelectionFraction: minimumSelectionFraction,
                        formattedStartTime: viewModel.isBookmarkClip ? viewModel.startClock : viewModel.formattedStartTime,
                        formattedEndTime: viewModel.isBookmarkClip ? viewModel.endClock : viewModel.formattedEndTime,
                        hint: viewModel.isBookmarkClip ? nil : "Drag the handles to choose the part you want to keep",
                        markerFraction: viewModel.bookmarkFraction
                    )
                    if viewModel.isBookmarkClip, let bookmarkTime = viewModel.bookmarkTime {
                        HStack {
                            Text(viewModel.startClock)
                            Spacer()
                            Text(DisplayFormatting.timeWithSeconds(bookmarkTime))
                                .foregroundStyle(Palette.ink)
                                .fontWeight(.semibold)
                            Spacer()
                            Text(viewModel.endClock)
                        }
                        .textStyle(.numericLabel)
                        .foregroundStyle(Palette.inkMuted)
                        .accessibilityElement(children: .combine)
                    }
                }
                .onChange(of: viewModel.startFraction) { _, fraction in
                    viewModel.showPreviewFrame(atFraction: fraction)
                }
                .onChange(of: viewModel.endFraction) { _, fraction in
                    viewModel.showPreviewFrame(atFraction: fraction)
                }

                Grid(horizontalSpacing: Spacing.s10) {
                    GridRow {
                        if viewModel.isBookmarkClip {
                            StatTile(label: "Before", value: viewModel.formattedBefore, size: .regular)
                            StatTile(label: "After", value: viewModel.formattedAfter, size: .regular)
                            StatTile(label: "Length", value: viewModel.formattedLength, size: .regular, isAccented: true)
                        } else {
                            StatTile(label: "Start", value: viewModel.formattedStartTime, size: .regular)
                            StatTile(label: "End", value: viewModel.formattedEndTime, size: .regular)
                            StatTile(label: "Length", value: viewModel.formattedSelectedDuration, size: .regular, isAccented: true)
                        }
                    }
                }

                if viewModel.isBookmarkClip {
                    keepClipOptions
                } else {
                    Label {
                        Text("Saves as a new clip in Clips. Your full recording is never changed.")
                    } icon: {
                        Image(systemName: Icon.info.systemName)
                            .foregroundStyle(Palette.inkMuted)
                    }
                    .textStyle(.caption)
                    .foregroundStyle(Palette.inkMuted)
                    .lineSpacing(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                Spacer(minLength: 0)

                Button {
                    viewModel.exportTrimmedClip()
                } label: {
                    HStack(spacing: Spacing.s8) {
                        Text("Save clip")
                        Text("· about \(viewModel.formattedEstimatedSize)")
                            .textStyle(.numericLabel)
                            .opacity(0.8)
                    }
                }
                .buttonStyle(.blackBox(.primary))
                .disabled(viewModel.isExporting || viewModel.previewPlayer == nil)
            }
            .padding(.horizontal, Spacing.s20)
            .padding(.top, Spacing.s8)
            .padding(.bottom, Spacing.s16)
            .screenBackground()
            .navigationTitle(viewModel.isBookmarkClip ? "Keep a clip" : "Trim clip")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if viewModel.isBookmarkClip, let bookmarkTime = viewModel.bookmarkTime {
                    ToolbarItem(placement: .principal) {
                        VStack(spacing: 0) {
                            Text("Keep a clip")
                                .textStyle(.navTitle)
                                .foregroundStyle(Palette.ink)
                            Text("Moment at \(DisplayFormatting.timeWithSeconds(bookmarkTime))")
                                .textStyle(.numericLabel)
                                .foregroundStyle(Palette.inkMuted)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(.isHeader)
                    }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .buttonStyle(.blackBox(.ghost, fullWidth: false))
                }
            }
            .overlay {
                if viewModel.isExporting {
                    TrimExportOverlay(
                        progress: viewModel.exportProgress,
                        formattedProgress: viewModel.formattedExportProgress
                    )
                }
            }
            .alert("Couldn't save the clip", isPresented: errorIsPresented) {
                Button("OK") {
                    viewModel.dismissError()
                }
            } message: {
                Text(viewModel.errorMessage ?? "")
            }
            .task {
                viewModel.onAppear()
            }
            .onDisappear {
                viewModel.close()
            }
            .onChange(of: viewModel.exportedClipId) { _, newValue in
                guard let id = newValue else { return }
                if viewModel.isBookmarkClip, let onSavedBookmark {
                    onSavedBookmark(id)
                } else {
                    dismiss()
                }
            }
        }
    }

    /// The gap warning, when this camera skips part of the moment, and Keep this clip.
    @ViewBuilder
    private var keepClipOptions: some View {
        if viewModel.missingFootageSeconds > 0 {
            Label {
                Text("The \(viewModel.role == .front ? "front" : "rear") camera has no footage for \(viewModel.formattedMissingFootage) of this moment. The clip skips that part.")
            } icon: {
                Image(systemName: Icon.warning.systemName)
            }
            .textStyle(.caption)
            .foregroundStyle(Palette.warning)
            .lineSpacing(2)
            .padding(.vertical, Spacing.s10)
            .padding(.horizontal, Spacing.s14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.warningSoft, in: .rect(cornerRadius: Radius.md))
        } else if viewModel.hasBookmarkCoverageGap {
            Text("The clip skips stretches without footage.")
                .textStyle(.caption)
                .foregroundStyle(Palette.inkMuted)
                .frame(maxWidth: .infinity, alignment: .leading)
        }

        HStack(spacing: Spacing.s12) {
            Image(systemName: "lock.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Palette.accent)
                .frame(width: 36, height: 36)
                .background(Palette.accentSoft, in: .rect(cornerRadius: Radius.sm))
                .accessibilityHidden(true)
            Toggle(isOn: $viewModel.protectClip) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Keep this clip")
                        .textStyle(.bodyStrong)
                        .foregroundStyle(Palette.ink)
                    Text("Automatic cleanup won’t delete it, even if the drive is deleted.")
                        .textStyle(.label)
                        .foregroundStyle(Palette.inkMuted)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .tint(Palette.accent)
        }
        .padding(.vertical, Spacing.s14)
        .padding(.horizontal, Spacing.s16)
        .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.xl))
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
}

/// Shown while the clip is being written.
private struct TrimExportOverlay: View {
    let progress: Double
    let formattedProgress: String

    var body: some View {
        ZStack {
            Palette.scrim
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: Spacing.s10) {
                HStack {
                    Text("Saving clip")
                        .textStyle(.bodyStrong)
                        .foregroundStyle(Palette.ink)

                    Spacer()

                    Text(formattedProgress)
                        .textStyle(.numericLabel, weight: .semibold)
                        .foregroundStyle(Palette.ink)
                }

                MeterBar(fraction: progress, accessibilityLabel: "Saving clip")
            }
            .padding(Spacing.s20)
            .background(Palette.surfaceRaised, in: .rect(cornerRadius: Radius.xxl))
            .padding(.horizontal, Spacing.s20)
        }
    }
}

#Preview {
    let clipsLibraryRefreshController = ClipsLibraryRefreshController()

    TrimView(
        viewModel: TrimViewModel(
            sessionId: "preview",
            database: try! DatabaseManager(),
            videoEditorService: VideoEditorService(),
            clipsLibraryRefreshController: clipsLibraryRefreshController
        )
    )
}
