import Foundation
import Observation

@MainActor
@Observable
final class PlannedTripViewModel {
    enum State {
        case loading
        case editing
        case armed(PlannedTrip)
        case failed
    }

    private(set) var state: State = .loading
    private(set) var isSaving = false
    private(set) var message: String?
    private(set) var preview: Loadable<PlannedRoute> = .idle
    var start: PlannedTrip.Endpoint? { didSet { preview = .idle } }
    var end: PlannedTrip.Endpoint? { didSet { preview = .idle } }
    var mode: TripRecordingMode = .video
    /// On by default, as the design shows it: the plan starts and stops by itself.
    var automatic = true

    private let routing = OSRMRouteClient.configured()
    private var previewRevision = 0
    private let automation: PlannedTripAutomation?
    private let location: LocationServiceProtocol?
    private let database: DatabaseManagerProtocol

    init(database: DatabaseManagerProtocol, automation: PlannedTripAutomation? = nil, location: LocationServiceProtocol? = nil) {
        self.database = database
        self.automation = automation
        self.location = location
    }

    func load() async {
        do {
            let plan = try await database.fetchArmedPlan()
            try Task.checkCancellation()
            if let plan {
                state = .armed(plan)
            } else {
                state = .editing
            }
        } catch is CancellationError {
            return
        } catch {
            state = .failed
        }
    }

    func previewRoute() async {
        guard let start, let end else { return }
        previewRevision += 1
        let revision = previewRevision
        preview = .loading
        do {
            let route = try await routing.route(from: start, to: end)
            guard !Task.isCancelled, revision == previewRevision, self.start == start, self.end == end else { return }
            preview = .loaded(route)
        } catch {
            guard !Task.isCancelled, revision == previewRevision, self.start == start, self.end == end else { return }
            preview = .failed("You can still arm or start this trip. Distance is measured as you drive.")
        }
    }

    /// Saves the plan. Returns it, so Start now can begin recording straight away.
    @discardableResult
    func arm() async -> PlannedTrip? {
        guard case .editing = state, !isSaving, let start, let end else { return nil }
        isSaving = true
        defer { isSaving = false }
        message = nil
        let route: PlannedRoute? = if case .loaded(let route) = preview { route } else { nil }
        let plan = PlannedTrip(start: start, end: end, requestedMode: mode, route: route, automatic: automatic)
        do {
            try await database.armPlan(plan)
            state = .armed(plan)
            if automatic { location?.requestPermission() }
            await automation?.restore()
            return plan
        } catch {
            message = "Couldn't save the plan. Reopen the planner to check for an existing plan."
            return nil
        }
    }

    func disarm(_ plan: PlannedTrip, edit: Bool) async {
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        message = nil
        do {
            guard try await database.cancelPlan(id: plan.id) else {
                await load()
                return
            }
            start = edit ? plan.start : nil
            end = edit ? plan.end : nil
            mode = plan.requestedMode
            automatic = plan.automatic == true
            state = .editing
            await automation?.restore()
        } catch {
            message = "Couldn't disarm the plan."
        }
    }
}
