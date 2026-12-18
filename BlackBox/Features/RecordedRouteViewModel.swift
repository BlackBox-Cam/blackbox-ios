import Foundation
import Observation

@MainActor
@Observable
final class RecordedRouteViewModel {
    private(set) var plannedRoute: PlannedRoute?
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
        plannedRoute = nil
        async let plan = database.fetchPlan(sessionID: session.id)

        do {
            let loaded = try await loader.load(session)
            guard !Task.isCancelled, revision == loadRevision else { return }
            route = .loaded(loaded)
        } catch {
            guard !Task.isCancelled, revision == loadRevision else { return }
            route = .failed("The recorded route could not be loaded.")
        }
        let routePreview = try? await plan?.route
        guard !Task.isCancelled, revision == loadRevision else { return }
        plannedRoute = routePreview
    }

    func invalidate() {
        loadRevision += 1
        route = .idle
        plannedRoute = nil
    }

    func formattedSpeed(_ speedKmh: Double?) -> String {
        speedKmh.map { appSettings.formatSpeed($0) } ?? "Speed unavailable"
    }
}
