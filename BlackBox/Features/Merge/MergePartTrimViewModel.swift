internal import AVFoundation
import Observation
import UIKit

/// Trim part N: choose the stretch of one part that goes into the merge. The source itself
/// is never changed; Done hands the new range back to the flow.
@MainActor
@Observable
final class MergePartTrimViewModel: Identifiable {
    let part: MergePart
    /// 1-based position in the merge.
    let partNumber: Int
    let partCount: Int

    var startFraction: Double
    var endFraction: Double

    private(set) var previewPlayer: AVPlayer?
    private(set) var isPreviewPlaying = false
    private(set) var filmstripFrames: [UIImage] = []

    static let minimumSelectionFraction: Double = 0.01

    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var selectionEndObserver: Any?

    init(part: MergePart, partNumber: Int, partCount: Int) {
        self.part = part
        self.partNumber = partNumber
        self.partCount = partCount

        let duration = max(part.fullDurationSeconds, 0.001)
        startFraction = min(max(part.trimStart / duration, 0), 1)
        endFraction = min(max(part.trimEnd / duration, 0), 1)
    }

    var title: String {
        "Trim part \(partNumber.formatted(.number))"
    }

    var badgeTitle: String {
        "Part \(partNumber.formatted(.number)) of \(partCount.formatted(.number))"
    }

    var startSeconds: Double {
        part.fullDurationSeconds * startFraction
    }

    var endSeconds: Double {
        part.fullDurationSeconds * endFraction
    }

    var formattedStart: String {
        DisplayFormatting.playbackTime(startSeconds)
    }

    var formattedEnd: String {
        DisplayFormatting.playbackTime(endSeconds)
    }

    var formattedKept: String {
        DisplayFormatting.playbackTime(max(endSeconds - startSeconds, 0))
    }

    func onAppear() {
        guard loadTask == nil else { return }

        var fullPart = part
        fullPart.trimStart = 0
        fullPart.trimEnd = part.fullDurationSeconds
        let segments = fullPart.segments
        let urls = part.media.files.map(\.url)

        loadTask = Task { [weak self] in
            if let composition = try? await MergeCompositionBuilder.build(from: segments) {
                guard !Task.isCancelled, let self else { return }
                let player = AVPlayer(playerItem: AVPlayerItem(asset: composition))
                previewPlayer = player
                showPreviewFrame(atFraction: startFraction)
            }

            let frames = (try? await VideoFrameGenerator.filmstrip(
                from: urls,
                count: TrimViewModel.filmstripFrameCount
            )) ?? []
            guard !Task.isCancelled else { return }
            self?.filmstripFrames = frames
        }
    }

    /// Plays from the start handle and stops at the end handle.
    func togglePreviewPlayback() {
        guard let previewPlayer else { return }

        if isPreviewPlaying {
            stopPreview()
            return
        }

        removeSelectionEndObserver()
        selectionEndObserver = previewPlayer.addBoundaryTimeObserver(
            forTimes: [NSValue(time: CMTime(seconds: endSeconds, preferredTimescale: 600))],
            queue: .main
        ) { [weak self] in
            MainActor.assumeIsolated {
                self?.stopPreview()
            }
        }

        previewPlayer.seek(
            to: CMTime(seconds: startSeconds, preferredTimescale: 600),
            toleranceBefore: .zero,
            toleranceAfter: .zero
        ) { [weak self] finished in
            guard finished else { return }
            Task { @MainActor in
                guard let self, self.isPreviewPlaying else { return }
                self.previewPlayer?.play()
            }
        }
        isPreviewPlaying = true
    }

    /// Shows the frame at a handle while it moves.
    func showPreviewFrame(atFraction fraction: Double) {
        guard let previewPlayer else { return }
        if isPreviewPlaying {
            stopPreview()
        }
        previewPlayer.seek(
            to: CMTime(seconds: part.fullDurationSeconds * min(max(fraction, 0), 1), preferredTimescale: 600),
            toleranceBefore: .zero,
            toleranceAfter: .zero
        )
    }

    func stopPreview() {
        previewPlayer?.pause()
        isPreviewPlaying = false
        removeSelectionEndObserver()
    }

    private func removeSelectionEndObserver() {
        if let selectionEndObserver {
            previewPlayer?.removeTimeObserver(selectionEndObserver)
        }
        selectionEndObserver = nil
    }

    deinit {
        loadTask?.cancel()
    }
}
