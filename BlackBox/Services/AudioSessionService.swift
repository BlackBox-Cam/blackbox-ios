internal import AVFoundation
import OSLog

@MainActor
final class AudioSessionService {
    enum InterruptionEvent: Sendable, Equatable {
        case began(reason: AVAudioSession.InterruptionReason?)
        case ended(shouldResume: Bool)
    }

    private let session: AVAudioSession
    private let logger = Logger(subsystem: "blackbox", category: "audio-session")
    nonisolated(unsafe) private var interruptionObserver: NSObjectProtocol?
    nonisolated(unsafe) private var routeChangeObserver: NSObjectProtocol?

    var onInterruption: (@MainActor (InterruptionEvent) -> Void)?

    init(session: AVAudioSession = .sharedInstance()) {
        self.session = session
        registerForInterruptions()
        registerForRouteChanges()
    }

    deinit {
        if let interruptionObserver {
            NotificationCenter.default.removeObserver(interruptionObserver)
        }
        if let routeChangeObserver {
            NotificationCenter.default.removeObserver(routeChangeObserver)
        }
    }

    func activateForRecording() {
        do {
            try session.setCategory(
                .playAndRecord,
                mode: .videoRecording,
                options: [
                    .mixWithOthers,
                    .allowBluetoothA2DP
                ]
            )

            try session.setActive(true)
            try preferBuiltInMicrophone()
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

    private func registerForRouteChanges() {
        routeChangeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: session,
            queue: .main
        ) { [weak self] notification in
            guard let self else { return }
            let reason = Self.routeChangeReason(from: notification)
            Task { @MainActor in
                self.handleRouteChange(reason)
            }
        }
    }

    private func handleRouteChange(_ reason: AVAudioSession.RouteChangeReason?) {
        guard let reason else { return }
        switch reason {
        case .newDeviceAvailable, .oldDeviceUnavailable, .routeConfigurationChange, .override, .categoryChange:
            do {
                try preferBuiltInMicrophone()
            } catch {
                logger.error("Failed to re-apply preferred microphone after route change: \(String(describing: error), privacy: .public)")
            }
        default:
            break
        }
    }

    private func preferBuiltInMicrophone() throws {
        guard let availableInputs = session.availableInputs else { return }

        if let builtInMic = availableInputs.first(where: { $0.portType == .builtInMic }) {
            try session.setPreferredInput(builtInMic)
            return
        }

        try session.setPreferredInput(nil)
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
            let reasonValue = userInfo[AVAudioSessionInterruptionReasonKey] as? UInt
            let reason = reasonValue.flatMap(AVAudioSession.InterruptionReason.init(rawValue:))
            return .began(reason: reason)
        case .ended:
            let optionsValue = userInfo[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            let options = AVAudioSession.InterruptionOptions(rawValue: optionsValue)
            return .ended(shouldResume: options.contains(.shouldResume))
        @unknown default:
            return nil
        }
    }

    nonisolated private static func routeChangeReason(from notification: Notification) -> AVAudioSession.RouteChangeReason? {
        guard
            let reasonValue = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
        else {
            return nil
        }

        return AVAudioSession.RouteChangeReason(rawValue: reasonValue)
    }
}
