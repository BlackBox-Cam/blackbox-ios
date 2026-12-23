import CoreLocation
import Foundation

@MainActor
final class VideoLocationOverlay {
    private struct Place {
        let anchor: CLLocation
        let name: String
        let resolvedAt: Date
    }

    private let engine: CaptureEngine
    private let lookup: VideoPlaceLookup
    private var startedAt: Date
    private var latest: CLLocation?
    private var cache: [Place] = []
    private var lastRequest: ContinuousClock.Instant?
    private var lookupTask: Task<Void, Never>?

    init(engine: CaptureEngine, lookup: VideoPlaceLookup = AppleVideoPlaceLookup(), startedAt: Date = .now) {
        self.engine = engine
        self.lookup = lookup
        self.startedAt = startedAt
    }

    isolated deinit {
        lookupTask?.cancel()
    }

    func resume(at date: Date) {
        lookupTask?.cancel()
        lookupTask = nil
        latest = nil
        startedAt = date
        engine.clearHUDLocation()
    }

    func update(_ location: CLLocation, now: Date = .now) {
        guard location.timestamp.timeIntervalSince(startedAt) >= 0, (0...10).contains(now.timeIntervalSince(location.timestamp)),
              (0...35).contains(location.horizontalAccuracy), CLLocationCoordinate2DIsValid(location.coordinate),
              latest.map({ $0.timestamp < location.timestamp }) ?? true else { return }
        latest = location
        cache.removeAll { now.timeIntervalSince($0.resolvedAt) > 300 }
        let cached = cache.last { $0.anchor.distance(from: location) <= 100 }
        publish(location, place: cached)

        let time = ContinuousClock.now
        guard cached == nil, lookupTask == nil,
              lastRequest.map({ $0.duration(to: time) >= .seconds(20) }) ?? true else { return }
        lastRequest = time
        lookupTask = Task { [weak self, lookup] in
            let result = try? await lookup.place(at: location)
            guard !Task.isCancelled, let self else { return }
            self.lookupTask = nil
            guard let result, let latest = self.latest,
                  latest.distance(from: location) <= 100,
                  (0...10).contains(Date.now.timeIntervalSince(latest.timestamp)) else { return }
            let label = result.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard !label.isEmpty else { return }
            let place = Place(anchor: location, name: String(label.prefix(72)), resolvedAt: .now)
            self.cache.append(place)
            if self.cache.count > 8 { self.cache.removeFirst() }
            self.publish(latest, place: place)
        }
    }

    private func publish(_ location: CLLocation, place: Place?) {
        let style = FloatingPointFormatStyle<Double>.number.locale(Locale(identifier: "en_US_POSIX"))
            .grouping(.never).precision(.fractionLength(4))
        let coordinate = location.coordinate
        let latitude = abs(coordinate.latitude).formatted(style)
        let longitude = abs(coordinate.longitude).formatted(style)
        let northSouth = coordinate.latitude < 0 ? "S" : "N"
        let eastWest = coordinate.longitude < 0 ? "W" : "E"
        engine.setHUDLocation(VideoHUDSnapshot.Fix(
            timestamp: location.timestamp,
            coordinates: "\(latitude)° \(northSouth), \(longitude)° \(eastWest)",
            place: place?.name, placeResolvedAt: place?.resolvedAt
        ))
    }
}
