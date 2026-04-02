import AVFoundation
import Foundation
import Observation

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

    private var timerTask: Task<Void, Never>?

    init(cameraService: CameraService) {
        self.cameraService = cameraService
    }

    var formattedElapsedTime: String {
        // Avoid String(format:) per project rules.
        let hours = elapsedSeconds / 3600
        let minutes = (elapsedSeconds % 3600) / 60
        let seconds = elapsedSeconds % 60
        return "\(twoDigits(hours)):\(twoDigits(minutes)):\(twoDigits(seconds))"
    }

    func onAppear() async {
        cameraService.start()
    }

    func toggleCamera() {
        cameraService.toggleCamera()
    }

    func toggleMute() {
        isMuted.toggle()
        // RecordingEngine hookup comes later in M2; for now this is UI state only.
    }

    func togglePause() {
        switch sessionState {
        case .recording:
            sessionState = .paused
            timerTask?.cancel()
        case .paused:
            sessionState = .recording
            startTimerIfNeeded()
        case .idle:
            sessionState = .recording
            startTimerIfNeeded()
        }
    }

    func stopSession() async -> String? {
        timerTask?.cancel()
        cameraService.stop()
        return "placeholder-session-id"
    }

    private func startTimerIfNeeded() {
        timerTask?.cancel()
        timerTask = Task { [weak self] in
            while let self, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { break }
                self.elapsedSeconds += 1
            }
        }
    }

    private func twoDigits(_ value: Int) -> String {
        value.formatted(.number.precision(.integerLength(2)))
    }
}
