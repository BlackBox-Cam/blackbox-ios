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

    @Test func templatesStayIndependentFromConfirmedAndRecordedPlans() async throws {
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let service = "blackbox-template-test.\(UUID())"
        defer {
            try? FileManager.default.removeItem(at: directory)
            SecItemDelete([
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: "location-encryption-v1",
                kSecUseDataProtectionKeychain as String: true
            ] as CFDictionary)
        }

        let url = directory.appending(path: "templates.sqlite")
        let key = LocationEncryptionKeyStore(service: service)
        let database = try DatabaseManager(databaseURL: url, locationKeyStore: key)
        let start = PlannedTrip.Endpoint(latitude: 5.55, longitude: -0.20, name: "Start")
        let end = PlannedTrip.Endpoint(latitude: 5.60, longitude: -0.18, name: "End")
        let stop = PlannedTrip.Stop(id: UUID(), endpoint: .init(latitude: 5.58, longitude: -0.19, name: "Stop"))
        let original = PlannedTrip(start: start, end: end, requestedMode: .noMedia, automatic: false, stops: [stop])
        try await database.armPlan(original)

        let planner = PlannedTripViewModel(database: database)
        #expect(await planner.saveTemplate(named: "  Morning drive  ", confirmedPlan: original))
        let initialTemplates = try await database.fetchTripTemplates()
        let template = try #require(initialTemplates.first)
        #expect(template.name == "Morning drive")
        #expect(template.plan.stops == [stop])
        #expect(try await database.fetchArmedPlan() == original)

        let session = Session(startTime: .now, recordingMode: .noMedia)
        #expect(try await database.claimPlan(id: original.id, session: session))
        planner.reuse(template.plan, editing: template)
        planner.setStop(id: stop.id, endpoint: end)
        #expect(await planner.saveTemplate(named: "  Updated  ", confirmedPlan: nil))
        #expect(try await database.fetchPlan(sessionID: session.id) == original)
        #expect(try await database.fetchArmedPlan() == nil)

        let reopened = try DatabaseManager(databaseURL: url, locationKeyStore: key)
        let savedTemplates = try await reopened.fetchTripTemplates()
        let updated = try #require(savedTemplates.first)
        #expect(savedTemplates.count == 1)
        #expect(updated.id == template.id)
        #expect(updated.name == "Updated")
        #expect(updated.plan.stops == [.init(id: stop.id, endpoint: end)])

        let reuse = PlannedTripViewModel(database: reopened)
        reuse.reuse(updated.plan)
        #expect(try await reopened.fetchArmedPlan() == nil)
        let armed = try #require(await reuse.arm())
        #expect(armed.id != updated.id)
        #expect(armed.stops == updated.plan.stops)
        try await reopened.deleteSession(id: session.id)
        #expect(try await reopened.fetchTripTemplates() == [updated])
        await reuse.deleteTemplate(updated)
        #expect(try await reopened.fetchTripTemplates().isEmpty)
        #expect(try await reopened.fetchArmedPlan() == armed)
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
