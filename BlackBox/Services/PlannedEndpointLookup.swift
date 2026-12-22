import CoreLocation
import MapKit

@MainActor
enum PlannedEndpointLookup {
    /// Up to six places matching `term`, biased to `region`. With `from`, each result carries its
    /// straight-line distance from there, as the planner lists them.
    static func search(_ term: String, near region: MKCoordinateRegion?, from origin: PlannedTrip.Endpoint? = nil) async throws -> [PlaceSearchResult] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = term
        if let region = region { request.region = region }
        let response = try await MKLocalSearch(request: request).start()
        try Task.checkCancellation()
        let originLocation = origin.map { CLLocation(latitude: $0.latitude, longitude: $0.longitude) }
        let matches = response.mapItems.prefix(6).compactMap { item -> PlaceSearchResult? in
            let coordinate: CLLocationCoordinate2D
            let area: String?
            if #available(iOS 26, *) {
                coordinate = item.location.coordinate
                area = item.address?.shortAddress
            } else {
                coordinate = item.placemark.coordinate
                area = [item.placemark.thoroughfare, item.placemark.locality]
                    .compactMap { $0 }
                    .joined(separator: ", ")
            }
            guard CLLocationCoordinate2DIsValid(coordinate) else { return nil }
            let endpoint = PlannedTrip.Endpoint(latitude: coordinate.latitude, longitude: coordinate.longitude, name: item.name ?? "Search result")
            let distance = originLocation.map { CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude).distance(from: $0) }
            return PlaceSearchResult(endpoint: endpoint, area: area?.isEmpty == false ? area : nil, distanceMetres: distance)
        }
        var unique: Set<PlannedTrip.Endpoint> = []
        return matches.filter { unique.insert($0.endpoint).inserted }
    }

    static func endpoint(
        at location: CLLocation,
        lookup: VideoPlaceLookup = AppleVideoPlaceLookup()
    ) async -> PlannedTrip.Endpoint {
        let coordinate = location.coordinate
        let name = (try? await lookup.place(at: location))?
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
        return PlannedTrip.Endpoint(
            latitude: coordinate.latitude,
            longitude: coordinate.longitude,
            name: name.flatMap { $0.isEmpty ? nil : $0 }
                ?? DisplayFormatting.coordinate(latitude: coordinate.latitude, longitude: coordinate.longitude)
        )
    }

    static func currentLocation() async -> PlannedTrip.Endpoint? {
        guard let fix = await currentFix(), !Task.isCancelled else { return nil }
        let resolved = await endpoint(at: fix)
        return Task.isCancelled ? nil : resolved
    }

    static func currentFix() async -> CLLocation? {
        await withTaskGroup(of: CLLocation?.self) { group in
            group.addTask {
                do {
                    for try await update in CLLocationUpdate.liveUpdates() {
                        if update.authorizationDenied || update.authorizationDeniedGlobally { return nil }
                        if let location = update.location,
                           location.horizontalAccuracy >= 0,
                           abs(location.timestamp.timeIntervalSinceNow) < 15 {
                            return location
                        }
                    }
                } catch {}
                return nil
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(15))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }
}
