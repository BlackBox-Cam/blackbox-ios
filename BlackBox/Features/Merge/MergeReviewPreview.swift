internal import AVFoundation
import Observation

/// Plays the parts back to back, trims applied, above the Review timeline. Rebuilt whenever
/// the parts change, on the same player so the picture stays in place.
@MainActor
@Observable
final class MergeReviewPreview {
    let player = AVPlayer()

    private(set) var currentSeconds: Double = 0
    private(set) var durationSeconds: Double = 0
    private(set) var isPlaying = false
    private(set) var isReady = false

    @ObservationIgnored private var buildTask: Task<Void, Never>?

    init() {
        _ = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.25, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            // Only `self`, weakly: the player keeps this closure.
            MainActor.assumeIsolated {
                self?.handleTimeUpdate(time)
            }
        }
    }

    var progressFraction: Double {
        durationSeconds > 0 ? min(currentSeconds / durationSeconds, 1) : 0
    }

    func load(segments: [MergeSegment]) {
        buildTask?.cancel()
        pause()
        isReady = false

        guard !segments.isEmpty else {
            player.replaceCurrentItem(with: nil)
            currentSeconds = 0
            durationSeconds = 0
            return
        }

        buildTask = Task { [weak self] in
            do {
                let composition = try await MergeCompositionBuilder.build(from: segments)
                guard !Task.isCancelled, let self else { return }
                let duration = CMTimeGetSeconds(composition.duration)
                player.replaceCurrentItem(with: AVPlayerItem(asset: composition))
                durationSeconds = duration.isFinite ? max(duration, 0) : 0
                currentSeconds = 0
                isReady = true
            } catch {
                // The preview is a convenience: the merge itself reports its own errors.
            }
        }
    }

    func togglePlayback() {
        guard isReady else { return }
        if isPlaying {
            pause()
        } else {
            if durationSeconds > 0, currentSeconds >= durationSeconds - 0.25 {
                seek(toFraction: 0)
            }
            player.play()
            isPlaying = true
        }
    }

    func pause() {
        player.pause()
        isPlaying = false
    }

    func seek(toFraction fraction: Double) {
        guard isReady else { return }
        let target = durationSeconds * min(max(fraction, 0), 1)
        currentSeconds = target
        player.seek(
            to: CMTime(seconds: target, preferredTimescale: 600),
            toleranceBefore: .zero,
            toleranceAfter: .zero
        )
    }

    /// Stops the preview and lets go of the joined video.
    func stop() {
        buildTask?.cancel()
        pause()
        player.replaceCurrentItem(with: nil)
        isReady = false
    }

    private func handleTimeUpdate(_ time: CMTime) {
        if time.seconds.isFinite {
            currentSeconds = min(max(time.seconds, 0), durationSeconds)
        }
        isPlaying = player.timeControlStatus != .paused
    }

    // The time observer goes with the player, which only this object holds.
    deinit {
        buildTask?.cancel()
    }
}
