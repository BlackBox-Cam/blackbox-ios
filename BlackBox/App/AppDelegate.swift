import UIKit

/// Exists only to tell UIKit which orientations are allowed at the moment, so the recording
/// screen can lock to landscape (see `OrientationLock`).
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        OrientationLock.supported
    }
}
