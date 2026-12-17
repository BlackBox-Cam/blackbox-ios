import CoreLocation

/// How BlackBox describes location to the driver: Home's chip and the recording HUD's GPS pill.
enum GPSStatus: Equatable {
    /// Home: location permission is granted. Recording: a recent, accurate fix.
    case ready
    /// Recording only: permission is granted but there is no usable fix yet, or it was lost.
    case searching
    /// Location permission has not been asked for yet.
    case notSetUp
    /// Location permission is denied or restricted.
    case off

    /// A fix older than this no longer counts as live.
    static let maximumFixAge: TimeInterval = 10
    /// A fix less precise than this is too weak to trust for speed and position.
    static let maximumAccuracyMetres: CLLocationAccuracy = 50

    /// Home's chip: based on permission only, with no location running.
    static func permission(_ status: CLAuthorizationStatus) -> GPSStatus {
        switch status {
        case .authorizedAlways, .authorizedWhenInUse:
            .ready
        case .notDetermined:
            .notSetUp
        default:
            .off
        }
    }

    /// The recording HUD: permission plus a fix no older than 10 s and accurate to 50 m.
    static func live(
        authorization: CLAuthorizationStatus,
        location: CLLocation?,
        now: Date
    ) -> GPSStatus {
        let permissionStatus = permission(authorization)
        guard permissionStatus == .ready else { return permissionStatus }

        guard let location,
              location.horizontalAccuracy >= 0,
              location.horizontalAccuracy <= maximumAccuracyMetres,
              now.timeIntervalSince(location.timestamp) <= maximumFixAge
        else {
            return .searching
        }

        return .ready
    }
}
