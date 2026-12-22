import Foundation
import Security
import Testing
@testable import BlackBox

@MainActor
struct PlannedTripEditingTests {
    @Test func routeRequestPreservesSevenWaypointOrder() throws {
        let baseURL = try #require(URL(string: "https://routing.example"))
        let waypoints = (0..<7).map {
            PlannedTrip.Endpoint(latitude: Double($0), longitude: -3, name: "Point \($0)")
        }
        let request = try OSRMRouteClient.requestURL(baseURL: baseURL, waypoints: waypoints)
        let coordinates = request.lastPathComponent.split(separator: ";")
        #expect(coordinates == ["-3.0,0.0", "-3.0,1.0", "-3.0,2.0", "-3.0,3.0", "-3.0,4.0", "-3.0,5.0", "-3.0,6.0"])
        #expect(throws: OSRMRouteClient.RouteError.invalidResponse) {
            try OSRMRouteClient.requestURL(baseURL: baseURL, waypoints: waypoints + [waypoints[0]])
        }
    }

    @Test func leavingTheEditorRestoresTheOriginalArmedPlan() async throws {
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let service = "blackbox-plan-test.\(UUID())"
        defer {
            try? FileManager.default.removeItem(at: directory)
            SecItemDelete([
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: "location-encryption-v1",
                kSecUseDataProtectionKeychain as String: true
            ] as CFDictionary)
        }

        let database = try DatabaseManager(
            databaseURL: directory.appending(path: "plan.sqlite"),
            locationKeyStore: LocationEncryptionKeyStore(service: service)
        )
        let start = PlannedTrip.Endpoint(latitude: 5.55, longitude: -0.20, name: "Start")
        let end = PlannedTrip.Endpoint(latitude: 5.60, longitude: -0.18, name: "End")
        let plan = PlannedTrip(start: start, end: end, requestedMode: .video, automatic: true)
        try await database.armPlan(plan)

        let planner = PlannedTripViewModel(database: database)
        await planner.load()
        #expect(planner.beginEditing(plan))
        #expect(try await database.fetchArmedPlan() == plan)

        planner.mode = .noMedia
        await planner.load()
        guard case .armed(let restored) = planner.state else {
            Issue.record("The original plan should be armed after returning to Home.")
            return
        }
        #expect(restored == plan)

        #expect(planner.beginEditing(plan))
        planner.mode = .noMedia
        let firstStop = UUID()
        let secondStop = UUID()
        planner.setStop(id: firstStop, endpoint: start)
        planner.setStop(id: secondStop, endpoint: end)
        planner.moveStop(id: secondStop, by: -1)
        let updated = try #require(await planner.arm())
        #expect(updated.stops.map(\.id) == [secondStop, firstStop])
        #expect(updated.requestedMode == .noMedia)
        #expect(try await database.fetchArmedPlan() == updated)

        #expect(planner.beginEditing(updated))
        #expect(try await database.cancelPlan(id: updated.id))
        #expect(await planner.arm() == nil)
        #expect(try await database.fetchArmedPlan() == nil)
    }
}
