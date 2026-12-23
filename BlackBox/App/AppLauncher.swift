import Foundation
import Observation
import OSLog
import Security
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

    private(set) var failure: LaunchFailure = .general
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
        failure = .general

        do {
            do {
                try await TemporaryShareFiles.recover()
            } catch {
                logger.error("Temporary share cleanup failed: \(String(describing: error), privacy: .public)")
            }
            let database = try await DatabaseManager.openForLaunch()
            let storageService = StorageService(database: database)
            // Best effort: a failed recovery never blocks launch.
            do {
                try await storageService.recoverTripMedia()
                try await TripAttachmentStore(database: database).recover()
            } catch {
                logger.error("Trip media recovery failed: \(String(describing: error), privacy: .public)")
            }
            let recoveredTrip = await CrashRecoveryService(database: database).recoverIfNeeded()
            try? await database.recoverScheduleClaims()

            state = .loading(.checkingStorage)
            _ = try? await storageService.storageWarningState()

            state = .loading(.loadingSettings)
            let container = DependencyContainer(database: database)
            if let recoveredTrip { container.restorePausedTrip(recoveredTrip) }

            await container.plannedAutomation.restore()

            if UIApplication.shared.applicationState != .background, !hasShownLogo, !UIAccessibility.isReduceMotionEnabled {
                try? await clock.sleep(until: startedAt.advanced(by: Self.logoDuration))
            }
            hasShownLogo = true
            state = .ready(container)
        } catch {
            logger.error("Launch failed: \(String(describing: error), privacy: .public)")
            switch error {
            case LocationEncryptionKeyStore.KeyError.missingKey, LocationEncryptionKeyStore.KeyError.invalidKeyData:
                failure = .keyMissing
            case LocationEncryptionKeyStore.KeyError.keychain(let status) where status == errSecInteractionNotAllowed:
                failure = .locked
            default:
                break
            }
            hasShownLogo = true
            state = .failed
        }
    }
}
