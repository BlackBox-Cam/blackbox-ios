import Foundation
import Observation

@MainActor
@Observable
final class RecordedRouteViewModel {
    private(set) var stopVisits: [TripStopVisit] = []
    private(set) var plan: PlannedTrip?
    var plannedRoute: PlannedRoute? { plan?.route }
    private(set) var route: Loadable<RecordedRoute?> = .idle

    private let database: DatabaseManagerProtocol
    private let loader: RecordedRouteLoader
    private let appSettings: AppSettings
    private var loadRevision = 0

    init(database: DatabaseManagerProtocol, appSettings: AppSettings) {
        self.database = database
        self.loader = RecordedRouteLoader(database: database)
        self.appSettings = appSettings
    }

    func load(_ session: Session) async {
        loadRevision += 1
        let revision = loadRevision
        route = .loading
        plan = nil
        stopVisits = []
        async let fetchedVisits = database.fetchStopVisits(sessionID: session.id)
        async let fetchedPlan = database.fetchPlan(sessionID: session.id)

        do {
            let loaded = try await loader.load(session)
            guard !Task.isCancelled, revision == loadRevision else { return }
            route = .loaded(loaded)
        } catch {
            guard !Task.isCancelled, revision == loadRevision else { return }
            route = .failed("The recorded route could not be loaded.")
        }
        let loadedPlan = try? await fetchedPlan
        let loadedVisits = (try? await fetchedVisits) ?? []
        guard !Task.isCancelled, revision == loadRevision else { return }
        plan = loadedPlan
        stopVisits = loadedVisits
    }

    func invalidate() {
        loadRevision += 1
        route = .idle
        plan = nil
        stopVisits = []
    }

    func formattedSpeed(_ speedKmh: Double?) -> String {
        speedKmh.map { appSettings.formatSpeed($0) } ?? "Speed unavailable"
    }
}
