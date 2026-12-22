import CoreLocation
import Testing
@testable import BlackBox

@MainActor
struct PlannedEndpointLookupTests {
    private struct Lookup: VideoPlaceLookup {
        let name: String?
        func place(at location: CLLocation) async throws -> String? { name }
    }

    @Test func resolvesTheNameWithoutMovingTheSelectedPoint() async {
        let location = CLLocation(latitude: 5.5613, longitude: -0.1792)
        let endpoint = await PlannedEndpointLookup.endpoint(
            at: location, lookup: Lookup(name: "  Ring Road East,\n Osu ")
        )

        #expect(endpoint.name == "Ring Road East, Osu")
        #expect(endpoint.latitude == location.coordinate.latitude)
        #expect(endpoint.longitude == location.coordinate.longitude)
    }

    @Test(arguments: [nil, "  "])
    func usesCoordinatesIfThePlaceHasNoName(name: String?) async {
        let location = CLLocation(latitude: 5.5613, longitude: -0.1792)
        let endpoint = await PlannedEndpointLookup.endpoint(at: location, lookup: Lookup(name: name))

        #expect(endpoint.name == DisplayFormatting.coordinate(latitude: 5.5613, longitude: -0.1792))
    }
}
