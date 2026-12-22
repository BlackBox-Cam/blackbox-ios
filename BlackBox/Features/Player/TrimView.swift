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
            VStack(spacing: Spacing.s20) {
                TrimPreview(
                    player: viewModel.previewPlayer,
                    isPlaying: viewModel.isPreviewPlaying,
                    onTogglePlayback: viewModel.togglePreviewPlayback
                )

                TrimTimelineView(
                    startFraction: $viewModel.startFraction,
                    endFraction: $viewModel.endFraction,
                    frames: viewModel.filmstripFrames,
                    minimumSelectionFraction: minimumSelectionFraction,
                    formattedStartTime: viewModel.formattedStartTime,
                    formattedEndTime: viewModel.formattedEndTime
                )
                .onChange(of: viewModel.startFraction) { _, fraction in
                    viewModel.showPreviewFrame(atFraction: fraction)
                }
                .onChange(of: viewModel.endFraction) { _, fraction in
                    viewModel.showPreviewFrame(atFraction: fraction)
                }

                Grid(horizontalSpacing: Spacing.s10) {
                    GridRow {
                        StatTile(label: "Start", value: viewModel.formattedStartTime, size: .regular)
                        StatTile(label: "End", value: viewModel.formattedEndTime, size: .regular)
                        StatTile(label: "Length", value: viewModel.formattedSelectedDuration, size: .regular, isAccented: true)
                    }
                }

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

                if viewModel.isBookmarkClip {
                    if viewModel.hasBookmarkCoverageGap {
                        Text("The excerpt skips intervals without footage.").font(.caption)
                    }
                    Toggle("Protect from automatic cleanup", isOn: $viewModel.protectClip)
                        .frame(minHeight: Metrics.touch)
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
            .navigationTitle("Trim clip")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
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
