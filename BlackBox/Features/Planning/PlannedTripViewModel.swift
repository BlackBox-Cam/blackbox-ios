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
    var start: PlannedTrip.Endpoint? { didSet { invalidatePreview() } }
    var end: PlannedTrip.Endpoint? { didSet { invalidatePreview() } }
    var stops: [PlannedTrip.Stop] = [] { didSet { invalidatePreview() } }

    func endpoint(for kind: PlanEndpointKind) -> PlannedTrip.Endpoint? {
        switch kind {
        case .start: start
        case .end: end
        case .stop(let id): stops.first { $0.id == id }?.endpoint
        }
    }

    func setStop(id: UUID, endpoint: PlannedTrip.Endpoint) {
        let stop = PlannedTrip.Stop(id: id, endpoint: endpoint)
        if let index = stops.firstIndex(where: { $0.id == id }) {
            stops[index] = stop
        } else if stops.count < PlannedTrip.maximumStops {
            stops.append(stop)
        }
    }

    func moveStop(id: UUID, by offset: Int) {
        guard let index = stops.firstIndex(where: { $0.id == id }),
              stops.indices.contains(index + offset) else { return }
        stops.swapAt(index, index + offset)
    }

    var mode: TripRecordingMode = .video
    var usesDualCamera = false
    /// On by default, as the design shows it: the plan starts and stops by itself.
    var automatic = true

    private var planRevision = 0
    private var originalPlan: PlannedTrip?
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
        guard !isSaving else { return }
        await reload()
    }

    private func reload() async {
        let revision = planRevision
        do {
            let plan = try await database.fetchArmedPlan()
            try Task.checkCancellation()
            guard revision == planRevision else { return }
            if originalPlan != nil { clearDraft() }
            if let plan {
                state = .armed(plan)
            } else {
                state = .editing
            }
        } catch is CancellationError {
            return
        } catch {
            guard revision == planRevision else { return }
            state = .failed
        }
    }

    private func invalidatePreview() {
        previewRevision += 1
        preview = .idle
    }

    func previewRoute() async {
        guard let start, let end else { return }
        previewRevision += 1
        let revision = previewRevision
        let stops = self.stops
        preview = .loading
        do {
            let route = try await routing.route(waypoints: [start] + stops.map(\.endpoint) + [end])
            try Task.checkCancellation()
            guard revision == previewRevision else { return }
            preview = .loaded(route)
        } catch {
            guard revision == previewRevision else { return }
            if Task.isCancelled {
                preview = .idle
                return
            }
            preview = .failed("You can still arm or start this trip. Distance is measured as you drive.")
        }
    }

    /// Saves the plan. Returns it, so Start now can begin recording straight away.
    @discardableResult
    func arm() async -> PlannedTrip? {
        guard case .editing = state, !isSaving, let start, let end else { return nil }
        planRevision += 1
        isSaving = true
        defer { isSaving = false }
        message = nil
        let route: PlannedRoute? = if case .loaded(let route) = preview { route } else { nil }
        let plan = PlannedTrip(
            start: start, end: end, requestedMode: mode, route: route, automatic: automatic,
            stops: stops, usesDualCamera: mode == .video && usesDualCamera ? true : nil
        )
        do {
            let saved: PlannedTrip
            if let originalPlan {
                let unchanged = originalPlan.start == start && originalPlan.end == end
                    && originalPlan.requestedMode == mode && (originalPlan.automatic == true) == automatic
                    && originalPlan.stops == stops && originalPlan.route == route && originalPlan.usesDualCamera == plan.usesDualCamera
                if unchanged {
                    guard try await database.fetchArmedPlan() == originalPlan else {
                        await reload()
                        message = "This trip is no longer armed. Check your planned trip and try again."
                        return nil
                    }
                    saved = originalPlan
                } else {
                    guard try await database.replaceArmedPlan(id: originalPlan.id, with: plan) else {
                        await reload()
                        message = "This trip is no longer armed. Check your planned trip and try again."
                        return nil
                    }
                    saved = plan
                }
            } else {
                try await database.armPlan(plan)
                saved = plan
            }
            originalPlan = nil
            state = .armed(saved)
            if saved != plan { return saved }
            if automatic { location?.requestPermission() }
            await automation?.restore()
            return saved
        } catch {
            message = "Couldn't save the plan. Reopen the planner to check for an existing plan."
            return nil
        }
    }

    @discardableResult
    func beginEditing(_ plan: PlannedTrip) -> Bool {
        guard !isSaving, case .armed(let armedPlan) = state, armedPlan == plan else { return false }
        planRevision += 1
        originalPlan = plan
        message = nil
        start = plan.start
        end = plan.end
        stops = plan.stops
        mode = plan.requestedMode
        usesDualCamera = plan.usesDualCamera == true
        automatic = plan.automatic == true
        if let route = plan.route { preview = .loaded(route) }
        state = .editing
        return true
    }

    private func clearDraft() {
        originalPlan = nil
        start = nil
        end = nil
        stops = []
        mode = .video
        usesDualCamera = false
        automatic = true
    }

    func disarm(_ plan: PlannedTrip) async {
        guard !isSaving else { return }
        planRevision += 1
        isSaving = true
        defer { isSaving = false }
        message = nil
        do {
            guard try await database.cancelPlan(id: plan.id) else {
                await reload()
                return
            }
            clearDraft()
            mode = plan.requestedMode
        usesDualCamera = plan.usesDualCamera == true
            automatic = plan.automatic == true
            state = .editing
            await automation?.restore()
        } catch {
            message = "Couldn't disarm the plan."
        }
    }
}
