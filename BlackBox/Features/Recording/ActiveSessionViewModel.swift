import AVFoundation
import Foundation
import Observation
import OSLog
import Synchronization
import UIKit

@MainActor
@Observable
final class ActiveSessionViewModel {
    enum SessionState: Equatable {
        case idle
        case recording
        case paused
    }

    private(set) var sessionState: SessionState = .idle
    private(set) var isMuted: Bool = false
    private(set) var currentSpeed: String = "0"
    private(set) var elapsedSeconds: Int = 0

    let cameraService: CameraService
    private let activeVideoCodec: VideoCodec

    @ObservationIgnored private let taskBag = TaskBag()
    @ObservationIgnored private var recordingEngine: RecordingEngine?
    private let logger = Logger(subsystem: "blackbox", category: "recording")

    init(cameraService: CameraService, activeVideoCodec: VideoCodec = .hevc) {
        self.cameraService = cameraService
        self.activeVideoCodec = activeVideoCodec
    }

    var formattedElapsedTime: String {
        // Avoid String(format:) per project rules.
        let hours = elapsedSeconds / 3600
        let minutes = (elapsedSeconds % 3600) / 60
        let seconds = elapsedSeconds % 60
        return "\(twoDigits(hours)):\(twoDigits(minutes)):\(twoDigits(seconds))"
    }

    func onAppear() async {
        await startRecording()
        cameraService.start()
    }

    func toggleCamera() {
        cameraService.toggleCamera()
    }

    func toggleMute() {
        isMuted.toggle()
        recordingEngine?.setMuted(isMuted)
    }

    func togglePause() {
        switch sessionState {
        case .recording:
            sessionState = .paused
            taskBag.cancelTimerTask()
        case .paused:
            sessionState = .recording
            startTimerIfNeeded()
        case .idle:
            sessionState = .recording
            startTimerIfNeeded()
        }
    }

    func stopSession() async -> String? {
        taskBag.cancelTimerTask()
        taskBag.cancelAutoStopTask()

        cameraService.stop()

        let outputURL = await stopRecording()
        if let outputURL {
            logRecordingOutput(url: outputURL, durationSeconds: max(elapsedSeconds, 1))
        }

        recordingEngine = nil
        sessionState = .idle
        return "placeholder-session-id"
    }

    private func startRecording() async {
        guard sessionState == .idle else { return }

        cameraService.engine.setVideoRotationAngle(currentCaptureVideoRotationAngle())
        let dimensions = await captureVideoDimensions()
        let outputURL = makeRecordingOutputURL()

        let engine = await startRecordingEngine(
            outputURL: outputURL,
            width: dimensions.width,
            height: dimensions.height
        )

        guard let engine else {
            logger.error("Failed to start writing.")
            return
        }

        recordingEngine = engine

        sessionState = .recording
        startTimerIfNeeded()

#if DEBUG
        taskBag.setAutoStopTask(Task { [weak self] in
            try? await Task.sleep(for: .seconds(60))
            guard let self, !Task.isCancelled else { return }
            _ = await self.stopSession()
        })
#endif
    }

    private func startRecordingEngine(outputURL: URL, width: Int, height: Int) async -> RecordingEngine? {
        await withCheckedContinuation { continuation in
            cameraService.engine.startRecording(
                to: outputURL,
                width: width,
                height: height,
                useHEVC: activeVideoCodec == .hevc,
                recordingPreset: cameraService.recordingPreset,
                isMuted: isMuted
            ) { engine in
                continuation.resume(returning: engine)
            }
        }
    }

    private func stopRecording() async -> URL? {
        await withCheckedContinuation { continuation in
            cameraService.engine.stopRecording { outputURL in
                continuation.resume(returning: outputURL)
            }
        }
    }

    private func captureVideoDimensions() async -> (width: Int, height: Int) {
        await withCheckedContinuation { continuation in
            cameraService.engine.currentVideoDimensions { width, height in
                continuation.resume(returning: (width, height))
            }
        }
    }

    private func currentCaptureVideoRotationAngle() -> CGFloat {
        switch UIDevice.current.orientation {
        case .portrait:
            90
        case .portraitUpsideDown:
            270
        case .landscapeLeft:
            180
        case .landscapeRight:
            0
        default:
            90
        }
    }

    private func makeRecordingOutputURL() -> URL {
         var directory = URL.applicationSupportDirectory
             .appending(path: "Recordings", directoryHint: .isDirectory)
#if DEBUG 
         directory = URL.documentsDirectory
            .appending(path: "Recordings", directoryHint: .isDirectory)
#endif
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: nil)

        let timestamp = Date.now.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false))
            .replacing(":", with: "-")
        return directory.appending(path: "test-\(timestamp).mp4", directoryHint: .notDirectory)
    }

    private func logRecordingOutput(url: URL, durationSeconds: Int) {
        let fileSizeBytes = (try? FileManager.default
            .attributesOfItem(atPath: url.path)[.size] as? NSNumber)?
            .int64Value

        if let fileSizeBytes {
            let megabytes = Double(fileSizeBytes) / 1_048_576.0
            let mbPerMinute = megabytes / (Double(durationSeconds) / 60.0)
            let megabytesString = megabytes.formatted(.number.precision(.fractionLength(2)))
            let mbPerMinuteString = mbPerMinute.formatted(.number.precision(.fractionLength(2)))
            logger.info("Recording saved: \(url.path, privacy: .public) — \(megabytesString, privacy: .public) MB (\(mbPerMinuteString, privacy: .public) MB/min)")
        } else {
            logger.info("Recording saved: \(url.path, privacy: .public) — (size unavailable)")
        }
    }

    private func startTimerIfNeeded() {
        taskBag.setTimerTask(Task { [weak self] in
            while let self, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { break }
                self.elapsedSeconds += 1
            }
        })
    }

    private func twoDigits(_ value: Int) -> String {
        value.formatted(.number.precision(.integerLength(2)))
    }
}

private final class TaskBag {
    private let timerTask = Mutex<Task<Void, Never>?>(nil)
    private let autoStopTask = Mutex<Task<Void, Never>?>(nil)

    nonisolated func setTimerTask(_ task: Task<Void, Never>) {
        timerTask.withLock { current in
            current?.cancel()
            current = task
        }
    }

    nonisolated func cancelTimerTask() {
        timerTask.withLock { current in
            current?.cancel()
            current = nil
        }
    }

    nonisolated func setAutoStopTask(_ task: Task<Void, Never>) {
        autoStopTask.withLock { current in
            current?.cancel()
            current = task
        }
    }

    nonisolated func cancelAutoStopTask() {
        autoStopTask.withLock { current in
            current?.cancel()
            current = nil
        }
    }

    nonisolated deinit {
        cancelTimerTask()
        cancelAutoStopTask()
    }
}
