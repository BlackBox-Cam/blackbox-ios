internal import AVFoundation
import SwiftUI
import UIKit

struct TrimView: View {
    @State private var viewModel: TrimViewModel
    @Environment(\.dismiss) private var dismiss

    private let minimumSelectionFraction: Double = 0.01

    init(viewModel: TrimViewModel) {
        _viewModel = State(wrappedValue: viewModel)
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
                .disabled(viewModel.isExporting)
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
                viewModel.stopPreview()
            }
            .onChange(of: viewModel.exportedClipId) { _, newValue in
                if newValue != nil {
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

/// The trim strip: the kept part is framed in `accent` with a 16pt handle on each side;
/// the parts outside it are dimmed.
private struct TrimTimelineView: View {
    @Binding var startFraction: Double
    @Binding var endFraction: Double

    let frames: [UIImage]
    let minimumSelectionFraction: Double
    let formattedStartTime: String
    let formattedEndTime: String

    private let handleWidth: CGFloat = 16
    private let accessibilityStep = 0.01

    var body: some View {
        VStack(spacing: Spacing.s10) {
            GeometryReader { geometry in
                let width = max(geometry.size.width, 1)
                let startX = CGFloat(startFraction) * width
                let endX = CGFloat(endFraction) * width

                ZStack(alignment: .leading) {
                    TrimFilmstrip(frames: frames)
                        .clipShape(.rect(cornerRadius: Radius.sm))
                        .padding(.vertical, Spacing.s4)
                        .accessibilityHidden(true)

                    // Dim what will be cut.
                    Palette.camera.opacity(0.6)
                        .frame(width: startX)
                        .clipShape(UnevenRoundedRectangle(topLeadingRadius: Radius.sm, bottomLeadingRadius: Radius.sm))
                        .padding(.vertical, Spacing.s4)

                    Palette.camera.opacity(0.6)
                        .frame(width: max(width - endX, 0))
                        .clipShape(UnevenRoundedRectangle(bottomTrailingRadius: Radius.sm, topTrailingRadius: Radius.sm))
                        .padding(.vertical, Spacing.s4)
                        .offset(x: endX)

                    // The kept part.
                    RoundedRectangle(cornerRadius: Radius.sm)
                        .strokeBorder(Palette.accent, lineWidth: 3)
                        .frame(width: max(endX - startX, handleWidth * 2))
                        .offset(x: startX)
                        .accessibilityHidden(true)

                    TrimHandle(edge: .leading, width: handleWidth)
                        .offset(x: startX)
                        .gesture(
                            DragGesture()
                                .onChanged { value in
                                    let fraction = clampedFraction(from: value.location.x, width: width)
                                    startFraction = min(fraction, endFraction - minimumSelectionFraction)
                                }
                        )
                        .accessibilityLabel("Start")
                        .accessibilityValue(formattedStartTime)
                        .accessibilityAdjustableAction { direction in
                            let delta = direction == .increment ? accessibilityStep : -accessibilityStep
                            startFraction = min(max(startFraction + delta, 0), endFraction - minimumSelectionFraction)
                        }

                    TrimHandle(edge: .trailing, width: handleWidth)
                        .offset(x: endX - handleWidth)
                        .gesture(
                            DragGesture()
                                .onChanged { value in
                                    let fraction = clampedFraction(from: value.location.x, width: width)
                                    endFraction = max(fraction, startFraction + minimumSelectionFraction)
                                }
                        )
                        .accessibilityLabel("End")
                        .accessibilityValue(formattedEndTime)
                        .accessibilityAdjustableAction { direction in
                            let delta = direction == .increment ? accessibilityStep : -accessibilityStep
                            endFraction = max(min(endFraction + delta, 1), startFraction + minimumSelectionFraction)
                        }
                }
            }
            .frame(height: 60)

            Text("Drag the handles to choose the part you want to keep")
                .textStyle(.label, weight: .medium)
                .foregroundStyle(Palette.inkMuted)
                .multilineTextAlignment(.center)
        }
    }

    private func clampedFraction(from locationX: CGFloat, width: CGFloat) -> Double {
        let rawValue = Double(locationX / width)
        return min(max(rawValue, 0), 1)
    }
}

/// One side handle of the trim frame: an `accent` bar with an `onAccent` grip line.
/// The hit area is widened to the 44pt minimum.
private struct TrimHandle: View {
    let edge: HorizontalEdge
    let width: CGFloat

    var body: some View {
        UnevenRoundedRectangle(
            topLeadingRadius: edge == .leading ? Radius.sm : 0,
            bottomLeadingRadius: edge == .leading ? Radius.sm : 0,
            bottomTrailingRadius: edge == .trailing ? Radius.sm : 0,
            topTrailingRadius: edge == .trailing ? Radius.sm : 0
        )
        .fill(Palette.accent)
        .frame(width: width)
        .overlay {
            Capsule()
                .fill(Palette.onAccent)
                .frame(width: 2, height: 16)
        }
        .frame(width: width)
        // Widen the touch area to the 44pt minimum without changing the drawn width.
        .contentShape(Rectangle().inset(by: -(Metrics.touch - width) / 2))
    }
}

/// The footage above the strip (197pt, `lg` corners) with a "Play selection" button that plays
/// from the start handle to the end handle.
private struct TrimPreview: View {
    let player: AVPlayer?
    let isPlaying: Bool
    let onTogglePlayback: () -> Void

    var body: some View {
        ZStack {
            Palette.camera

            if let player {
                PlayerSurface(player: player)
                    .accessibilityHidden(true)

                Button(
                    isPlaying ? "Pause" : "Play selection",
                    systemImage: isPlaying ? Icon.pause.systemName : Icon.play.systemName,
                    action: onTogglePlayback
                )
                .labelStyle(.iconOnly)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(Palette.onFootage)
                .frame(width: Metrics.button, height: Metrics.button)
                .background(Palette.footageBadge, in: .circle)
                .contentShape(.circle)
                .buttonStyle(.plain)
            } else {
                ProgressView()
                    .tint(Palette.onFootage)
            }
        }
        .frame(height: 197)
        .clipShape(.rect(cornerRadius: Radius.lg))
    }
}

/// Eight frames across the drive under the trim handles; `cameraSky` until they load.
private struct TrimFilmstrip: View {
    let frames: [UIImage]

    var body: some View {
        ZStack {
            Palette.cameraSky

            HStack(spacing: 0) {
                ForEach(frames, id: \.self) { frame in
                    Image(uiImage: frame)
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipped()
                }
            }
        }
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
