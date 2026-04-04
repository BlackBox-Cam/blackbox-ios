import AVFoundation
import OSLog

@MainActor
final class AudioSessionService {
    enum InterruptionEvent: Sendable, Equatable {
        case began
        case ended(shouldResume: Bool)
    }

    private let session: AVAudioSession
    private let logger = Logger(subsystem: "blackbox", category: "audio-session")
    nonisolated(unsafe) private var interruptionObserver: NSObjectProtocol?

    var onInterruption: (@MainActor (InterruptionEvent) -> Void)?

    init(session: AVAudioSession = .sharedInstance()) {
        self.session = session
        registerForInterruptions()
    }

    deinit {
        if let interruptionObserver {
            NotificationCenter.default.removeObserver(interruptionObserver)
        }
    }

    func activateForRecording() {
        do {
            try session.setCategory(
                .playAndRecord,
                mode: .videoRecording,
                options: [
                    .mixWithOthers,
                    .allowBluetoothHFP
                ]
            )

            try session.setActive(true)
        } catch {
            logger.error("Failed to activate AVAudioSession: \(String(describing: error), privacy: .public)")
        }
    }

    func deactivate() {
        do {
            try session.setActive(false, options: [.notifyOthersOnDeactivation])
        } catch {
            logger.error("Failed to deactivate AVAudioSession: \(String(describing: error), privacy: .public)")
        }
    }

    private func registerForInterruptions() {
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: session,
            queue: .main
        ) { [weak self] notification in
            guard let self else { return }
            guard let event = Self.interruptionEvent(from: notification) else { return }

            Task { @MainActor in
                self.onInterruption?(event)
            }
        }
    }

    nonisolated private static func interruptionEvent(from notification: Notification) -> InterruptionEvent? {
        guard
            let userInfo = notification.userInfo,
            let typeValue = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
            let type = AVAudioSession.InterruptionType(rawValue: typeValue)
        else {
            return nil
        }

        switch type {
        case .began:
            return .began
        case .ended:
            let optionsValue = userInfo[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            let options = AVAudioSession.InterruptionOptions(rawValue: optionsValue)
            return .ended(shouldResume: options.contains(.shouldResume))
        @unknown default:
            return nil
        }
    }
}
