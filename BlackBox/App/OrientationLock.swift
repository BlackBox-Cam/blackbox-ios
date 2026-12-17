import UIKit

/// The orientations BlackBox allows right now. Most screens turn with the phone; the
/// recording screen locks to landscape, the way the phone sits in a windscreen mount and the
/// way BlackBox records.
@MainActor
enum OrientationLock {
    /// Matches `UISupportedInterfaceOrientations` in the project settings.
    static let appDefault: UIInterfaceOrientationMask = .all

    /// Read by `AppDelegate` whenever UIKit asks which orientations are allowed.
    private(set) static var supported: UIInterfaceOrientationMask = appDefault

    /// Allows only `mask`, rotating the screen into it straight away if needed.
    static func set(_ mask: UIInterfaceOrientationMask) {
        guard supported != mask else { return }
        supported = mask

        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        for scene in scenes {
            for window in scene.windows {
                window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            }
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask))
        }
    }

    /// Lets the phone turn freely again.
    static func reset() {
        set(appDefault)
    }
}
