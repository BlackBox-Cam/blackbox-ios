import CoreLocation
import MapKit

@MainActor
enum PlannedEndpointLookup {
    static func search(_ term: String, near region: MKCoordinateRegion?) async throws -> [PlannedTrip.Endpoint] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = term
        if let region = region { request.region = region }
        let response = try await MKLocalSearch(request: request).start()
        try Task.checkCancellation()
        let matches = response.mapItems.prefix(6).compactMap { item -> PlannedTrip.Endpoint? in
            let coordinate: CLLocationCoordinate2D
            if #available(iOS 26, *) {
                coordinate = item.location.coordinate
            } else {
                coordinate = item.placemark.coordinate
            }
            guard CLLocationCoordinate2DIsValid(coordinate) else { return nil }
            return PlannedTrip.Endpoint(latitude: coordinate.latitude, longitude: coordinate.longitude, name: item.name ?? "Search result")
        }
        var unique: Set<PlannedTrip.Endpoint> = []
        return matches.filter { unique.insert($0).inserted }
    }

    static func currentLocation() async -> PlannedTrip.Endpoint? {
        await withTaskGroup(of: PlannedTrip.Endpoint?.self) { group in
            group.addTask {
                do {
                    for try await update in CLLocationUpdate.liveUpdates() {
                        if update.authorizationDenied || update.authorizationDeniedGlobally { return nil }
                        if let location = update.location,
                           location.horizontalAccuracy >= 0,
                           abs(location.timestamp.timeIntervalSinceNow) < 15 {
                            return PlannedTrip.Endpoint(
                                latitude: location.coordinate.latitude, longitude: location.coordinate.longitude,
                                name: "Current location"
                            )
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
