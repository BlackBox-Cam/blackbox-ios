import CoreLocation
import Foundation

/// Fixes from a location manager that doesn't pause while the phone is still.
/// `CLLocationUpdate.liveUpdates` stops delivering once the phone is stationary, which is
/// exactly when a scheduled start or an armed start needs to know where you are.
/// One consumer at a time; updates stop when the stream is no longer read.
@MainActor
final class ContinuousLocationFeed: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var continuation: AsyncStream<CLLocation>.Continuation?
    private var token = 0

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.activityType = .automotiveNavigation
        manager.pausesLocationUpdatesAutomatically = false
    }

    func locations() -> AsyncStream<CLLocation> {
        continuation?.finish()
        token += 1
        let current = token
        let (stream, continuation) = AsyncStream<CLLocation>.makeStream(bufferingPolicy: .bufferingNewest(4))
        continuation.onTermination = { [weak self] _ in
            Task { @MainActor in
                guard let self, self.token == current else { return }
                self.continuation = nil
                self.manager.stopUpdatingLocation()
            }
        }
        self.continuation = continuation
        manager.startUpdatingLocation()
        return stream
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor [weak self] in
            for location in locations.sorted(by: { $0.timestamp < $1.timestamp }) {
                self?.continuation?.yield(location)
            }
        }
    }
}
