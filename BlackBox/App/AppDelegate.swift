import UIKit

/// Handles startup and recording orientation for UIKit entry points.
@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate {
    let launcher = AppLauncher()

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        Task { [launcher] in await launcher.start() }
        return true
    }

    func applicationProtectedDataDidBecomeAvailable(_ application: UIApplication) {
        guard launcher.isFailed else { return }
        Task { [launcher] in await launcher.start() }
    }

    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        OrientationLock.supported
    }
}
