import CoreLocation
import Observation

@MainActor
@Observable
final class LocationService: NSObject, CLLocationManagerDelegate, LocationServiceProtocol {
    private let manager = CLLocationManager()
    @ObservationIgnored private var traceSequence = 0
    @ObservationIgnored private var traceContinuation: AsyncStream<LocationTraceUpdate>.Continuation?

    private(set) var currentLocation: CLLocation?
    private(set) var authorizationStatus: CLAuthorizationStatus

    override init() {
        self.authorizationStatus = manager.authorizationStatus
        super.init()

        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.activityType = .automotiveNavigation
        manager.allowsBackgroundLocationUpdates = true
        manager.pausesLocationUpdatesAutomatically = false
    }

    func traceLocations() -> AsyncStream<LocationTraceUpdate> {
        traceContinuation?.finish()
        let updates = AsyncStream<LocationTraceUpdate>.makeStream(bufferingPolicy: .bufferingNewest(8))
        traceSequence = 0
        traceContinuation = updates.continuation
        return updates.stream
    }

    func requestPermission() {
        manager.requestAlwaysAuthorization()
    }

    func startUpdating() {
        manager.startUpdatingLocation()
    }

    func stopUpdating() {
        manager.stopUpdatingLocation()
        traceContinuation?.finish()
        traceContinuation = nil
    }

    nonisolated func locationManager(
        _ manager: CLLocationManager,
        didUpdateLocations locations: [CLLocation]
    ) {
        guard !locations.isEmpty else { return }

        Task { @MainActor [weak self] in
            guard let self else { return }
            let ordered = locations.sorted {
                $0.timestamp.timeIntervalSinceReferenceDate < $1.timestamp.timeIntervalSinceReferenceDate
            }
            let previousTimestamp = self.currentLocation?.timestamp.timeIntervalSinceReferenceDate ?? -.infinity
            if let latest = ordered.last, latest.timestamp.timeIntervalSinceReferenceDate >= previousTimestamp {
                self.currentLocation = latest
            }
            if let continuation = self.traceContinuation {
                continuation.yield(LocationTraceUpdate(sequence: self.traceSequence, locations: ordered))
                self.traceSequence += 1
            }
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus

        Task { @MainActor [weak self] in
            self?.authorizationStatus = status
        }
    }
}
