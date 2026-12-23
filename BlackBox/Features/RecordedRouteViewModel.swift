import Foundation
import Observation

@MainActor
@Observable
final class RecordedRouteViewModel {
    private(set) var stopVisits: [TripStopVisit] = []
    private(set) var addedStops: [TripAddedStop] = []
    private(set) var plan: PlannedTrip?
    /// Planned stops and stops added during the trip, in the order of the trip.
    var reviewStops: [PlannedTrip.Stop] {
        TripAddedStop.itinerary(planned: plan?.stops ?? [], added: addedStops)
    }
    var stopPins: [TripStopPin] {
        TripStopPin.pins(stops: reviewStops) { stop in stopVisits.first { $0.id == stop.id } }
    }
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
        addedStops = []
        async let fetchedVisits = database.fetchStopVisits(sessionID: session.id)
        async let fetchedAdded = database.fetchAddedStops(sessionID: session.id)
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
        let loadedAdded = (try? await fetchedAdded) ?? []
        guard !Task.isCancelled, revision == loadRevision else { return }
        plan = loadedPlan
        stopVisits = loadedVisits
        addedStops = loadedAdded
    }

    func invalidate() {
        loadRevision += 1
        route = .idle
        plan = nil
        stopVisits = []
        addedStops = []
    }

    func formattedSpeed(_ speedKmh: Double?) -> String {
        speedKmh.map { appSettings.formatSpeed($0) } ?? "Speed unavailable"
    }
}
