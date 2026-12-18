import CoreLocation
import MapKit

@MainActor
protocol VideoPlaceLookup {
    func place(at location: CLLocation) async throws -> String?
}

@MainActor
struct AppleVideoPlaceLookup: VideoPlaceLookup {
    func place(at location: CLLocation) async throws -> String? {
        if #available(iOS 26, *) {
            guard let request = MKReverseGeocodingRequest(location: location) else { return nil }
            let item = try await request.mapItems.first
            return item?.address?.shortAddress ?? item?.name
        } else {
            return try await legacyPlace(at: location)
        }
    }

    @available(iOS, introduced: 18, obsoleted: 26)
    private func legacyPlace(at location: CLLocation) async throws -> String? {
        let placemark = try await CLGeocoder().reverseGeocodeLocation(location).first
        return placemark?.thoroughfare ?? placemark?.subLocality ?? placemark?.locality
    }
}
