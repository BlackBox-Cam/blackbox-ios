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

    /// Puts a dragged stop where another stop is, shifting the rest.
    func moveStop(id: UUID, to target: UUID) {
        guard let from = stops.firstIndex(where: { $0.id == id }),
              let to = stops.firstIndex(where: { $0.id == target }), from != to else { return }
        let stop = stops.remove(at: from)
        stops.insert(stop, at: to)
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

    var canStartScheduledTrip: Bool { automation?.canStartScheduledTrip ?? true }
    private(set) var schedules: [TripSchedule] = []
    /// Set from History's "Saved routes": the planner opens its saved routes when it appears.
    var requestsSavedRoutes = false
    private(set) var editingSchedule: TripSchedule?
    private(set) var scheduleError: String?
    private let scheduleReminders = TripScheduleReminders()
    private(set) var templates: [TripTemplate] = []
    private(set) var editingTemplate: TripTemplate?
    private(set) var templateError: String?
    private(set) var reuseNotice: String?
    private var isReuseDraft = false
    /// Planning a new trip while another is armed. Only one trip can be armed, so this one can
    /// only be scheduled.
    private(set) var isPlanningAnother = false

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
            if originalPlan != nil || isReuseDraft || editingTemplate != nil || isPlanningAnother { clearDraft() }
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
        guard case .editing = state, editingTemplate == nil, editingSchedule == nil, !isSaving, let plan = draftPlan() else { return nil }
        planRevision += 1
        isSaving = true
        defer { isSaving = false }
        message = nil
        do {
            let saved: PlannedTrip
            if let originalPlan {
                let unchanged = originalPlan.start == plan.start && originalPlan.end == plan.end
                    && originalPlan.requestedMode == plan.requestedMode && (originalPlan.automatic == true) == automatic
                    && originalPlan.stops == plan.stops && originalPlan.route == plan.route
                    && originalPlan.usesDualCamera == plan.usesDualCamera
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
            isReuseDraft = false
            state = .armed(saved)
            if saved != plan { return saved }
            if automatic { location?.requestPermission() }
            await automation?.restore()
            return saved
        } catch EncryptedPlannedTrips.PlanError.alreadyArmed {
            message = "Another trip is armed. Cancel it from Home before arming this route."
            return nil
        } catch {
            message = "Couldn't save the plan."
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

    /// Starts a new, empty plan. An armed trip stays as it is, and the new plan can then only
    /// be scheduled.
    func planAnother() {
        guard !isSaving else { return }
        let hasArmedPlan: Bool
        switch state {
        case .armed: hasArmedPlan = true
        case .editing: hasArmedPlan = false
        case .loading, .failed: return
        }
        planRevision += 1
        clearDraft()
        isPlanningAnother = hasArmedPlan
        state = .editing
    }

    func reuse(_ plan: PlannedTrip, editing template: TripTemplate? = nil) {
        guard !isSaving else { return }
        planRevision += 1
        clearDraft()
        isReuseDraft = true
        editingTemplate = template
        start = plan.start
        end = plan.end
        stops = plan.stops
        mode = plan.requestedMode
        automatic = plan.automatic == true
        if plan.usesDualCamera == true, mode == .video {
            usesDualCamera = DualCameraDevices.isSupported
            if !usesDualCamera {
                reuseNotice = "Dual Camera is unavailable on this device. Video will use one camera."
            }
        }
        state = .editing
    }

    func editSchedule(_ schedule: TripSchedule) {
        guard schedule.status.isEditable, !isSaving else { return }
        reuse(schedule.plan)
        editingSchedule = schedule
    }

    func loadSchedules() async {
        do {
            let loaded = try await database.fetchTripSchedules()
            try Task.checkCancellation()
            schedules = loaded
            scheduleError = nil
        } catch is CancellationError {
            return
        } catch {
            scheduleError = "Couldn’t load scheduled trips."
        }
    }

    func confirmSchedule(at date: Date, timeZone: TimeZone) async -> Bool {
        guard !isSaving, let plan = draftPlan() else { return false }
        isSaving = true
        defer { isSaving = false }
        do {
            guard let schedule = try await database.confirmTripSchedule(
                plan: plan, at: date, timeZone: timeZone, replacing: editingSchedule
            ) else {
                message = date.timeIntervalSinceNow <= 0 ? "Choose a future start time." : "This schedule has changed. Reopen it to edit."
                return false
            }
            location?.requestPermission()
            await scheduleReminders.replace(for: schedule)
            automation?.schedulesChanged()
            message = "Trip scheduled."
            return true
        } catch {
            message = "Couldn’t schedule this trip."
            return false
        }
    }

    func cancelSchedule(_ schedule: TripSchedule) async {
        do {
            if try await database.cancelTripSchedule(schedule) {
                scheduleReminders.cancel(scheduleID: schedule.id)
                automation?.schedulesChanged()
            }
            await loadSchedules()
        } catch {
            scheduleError = "Couldn’t cancel the schedule."
        }
    }

    func loadTemplates() async {
        do {
            let saved = try await database.fetchTripTemplates()
            try Task.checkCancellation()
            templates = saved.sorted {
                $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
            templateError = nil
        } catch is CancellationError {
            return
        } catch {
            templateError = "Couldn’t load saved routes."
        }
    }

    func saveTemplate(named input: String, confirmedPlan: PlannedTrip?) async -> Bool {
        guard !isSaving, let plan = confirmedPlan ?? draftPlan() else { return false }
        let name = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return false }
        isSaving = true
        defer { isSaving = false }
        let template = editingTemplate
        let record = TripTemplate(id: template?.id ?? UUID().uuidString, name: name, plan: plan)
        do {
            guard try await database.saveTripTemplate(record, replacing: template != nil) else {
                message = "This route was deleted."
                return false
            }
            message = "Route saved."
            return true
        } catch {
            message = "Couldn’t save the route."
            return false
        }
    }

    /// The plan as it stands on screen, for the Save this route sheet.
    var currentDraft: PlannedTrip? { draftPlan() }

    func renameTemplate(_ template: TripTemplate, to input: String) async -> Bool {
        let name = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return false }
        do {
            let renamed = TripTemplate(id: template.id, name: name, plan: template.plan)
            guard try await database.saveTripTemplate(renamed, replacing: true) else {
                templateError = "This route was deleted."
                await loadTemplates()
                return false
            }
            await loadTemplates()
            return true
        } catch {
            templateError = "Couldn’t rename the route."
            return false
        }
    }

    func deleteTemplate(_ template: TripTemplate) async {
        do {
            try await database.deleteTripTemplate(id: template.id)
            await loadTemplates()
        } catch {
            templateError = "Couldn’t delete the route."
        }
    }

    private func draftPlan() -> PlannedTrip? {
        guard let start, let end else { return nil }
        let route: PlannedRoute? = if case .loaded(let route) = preview { route } else { nil }
        return PlannedTrip(
            start: start, end: end, requestedMode: mode, route: route, automatic: automatic,
            stops: stops, usesDualCamera: mode == .video && usesDualCamera ? true : nil
        )
    }

    private func clearDraft() {
        message = nil
        reuseNotice = nil
        isReuseDraft = false
        isPlanningAnother = false
        editingTemplate = nil
        editingSchedule = nil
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
