import Foundation
import Observation
import OSLog
import UIKit

/// Starts BlackBox in the steps the loading screen shows, and keeps that screen up until the
/// logo has finished drawing so it never flashes past.
@MainActor
@Observable
final class AppLauncher {
    enum State {
        case loading(LaunchStep)
        case ready(DependencyContainer)
        case failed
    }

    private(set) var state: State = .loading(.openingDrives)

    /// How long the loading screen stays up at least, so the logo finishes drawing
    /// (see `LaunchLogoView`). Only the first attempt waits; Try again doesn't.
    static let logoDuration: Duration = .seconds(LaunchLogoView.drawDuration)

    private var hasShownLogo = false
    private var isStarting = false

    private let logger = Logger(subsystem: "blackbox", category: "launch")

    var container: DependencyContainer? {
        if case .ready(let container) = state { return container }
        return nil
    }

    var isFailed: Bool {
        if case .failed = state { return true }
        return false
    }

    /// The step under way, or `nil` once finished or failed.
    var currentStep: LaunchStep? {
        if case .loading(let step) = state { return step }
        return nil
    }

    func start() async {
        if case .ready = state { return }
        // A second tap on Try again while an attempt runs does nothing.
        guard !isStarting else { return }
        isStarting = true
        defer { isStarting = false }

        let clock = ContinuousClock()
        let startedAt = clock.now
        state = .loading(.openingDrives)

        do {
            let database = try await DatabaseManager.openForLaunch()
            // Best effort: a failed recovery never blocks launch.
            await CrashRecoveryService(database: database).recoverIfNeeded()

            state = .loading(.checkingStorage)
            let storageService = StorageService(database: database)
            _ = try? await storageService.storageWarningState()

            state = .loading(.preparingCamera)
            let container = DependencyContainer(database: database)

            if !hasShownLogo, !UIAccessibility.isReduceMotionEnabled {
                try? await clock.sleep(until: startedAt.advanced(by: Self.logoDuration))
            }
            hasShownLogo = true
            state = .ready(container)
        } catch {
            logger.error("Launch failed: \(String(describing: error), privacy: .public)")
            hasShownLogo = true
            state = .failed
        }
    }
}
