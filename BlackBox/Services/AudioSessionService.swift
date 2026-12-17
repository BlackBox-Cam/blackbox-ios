internal import AVFoundation
import OSLog

@MainActor
final class AudioSessionService {
    enum InterruptionEvent: Sendable, Equatable {
        case began(reason: AVAudioSession.InterruptionReason?)
        case ended(shouldResume: Bool)
    }

    /// Always the shared session, so `setActive` can be called on it off the main actor
    /// without handing a non-Sendable object across threads.
    private var session: AVAudioSession {
        .sharedInstance()
    }
    private let logger = Logger(subsystem: "blackbox", category: "audio-session")
    nonisolated(unsafe) private var interruptionObserver: NSObjectProtocol?
    nonisolated(unsafe) private var routeChangeObserver: NSObjectProtocol?

    var onInterruption: (@MainActor (InterruptionEvent) -> Void)?

    init() {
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

    /// Configures the session for recording and activates it. Activation runs off the main
    /// thread because it can block while iOS sets up audio.
    func activateForRecording() async {
        do {
            try session.setCategory(
                .playAndRecord,
                mode: .videoRecording,
                options: [
                    .mixWithOthers,
                    .allowBluetoothA2DP
                ]
            )

            try await Self.setSharedSessionActive(true)
            try preferBuiltInMicrophone()
        } catch {
            logger.error("Failed to activate AVAudioSession: \(String(describing: error), privacy: .public)")
        }
    }

    /// Deactivates the session and lets other apps' audio resume. Runs off the main thread.
    func deactivate() async {
        do {
            try await Self.setSharedSessionActive(false, options: [.notifyOthersOnDeactivation])
        } catch {
            logger.error("Failed to deactivate AVAudioSession: \(String(describing: error), privacy: .public)")
        }
    }

    /// `setActive` can block for a noticeable time, so it runs on the concurrent pool rather than
    /// the caller's actor.
    @concurrent
    nonisolated private static func setSharedSessionActive(
        _ active: Bool,
        options: AVAudioSession.SetActiveOptions = []
    ) async throws {
        try AVAudioSession.sharedInstance().setActive(active, options: options)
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
