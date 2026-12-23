import CoreLocation
import Foundation

/// Region events prompt verification. They never establish presence by themselves.
@MainActor
final class TripScheduleRegions {
    private var monitor: CLMonitor?
    private var opening: Task<CLMonitor, Never>?
    private var revision = 0

    isolated deinit { opening?.cancel() }

    func reconcile(_ schedules: [TripSchedule]) async {
        revision += 1
        let current = revision
        let monitor = await openMonitor()
        guard current == revision, !Task.isCancelled else { return }
        let expected = Dictionary(uniqueKeysWithValues: Self.monitoredSchedules(schedules).map {
            (identifier($0), $0.plan.start)
        })
        let installed = await monitor.identifiers
        for id in installed where expected[id] == nil {
            guard current == revision, !Task.isCancelled else { return }
            await monitor.remove(id)
        }
        for (id, endpoint) in expected where !installed.contains(id) {
            guard current == revision, !Task.isCancelled else { return }
            let center = CLLocationCoordinate2D(latitude: endpoint.latitude, longitude: endpoint.longitude)
            let condition = CLMonitor.CircularGeographicCondition(center: center, radius: PlannedTripDwell.radius)
            await monitor.add(condition, identifier: id)
        }
    }

    nonisolated static func monitoredSchedules(_ schedules: [TripSchedule]) -> [TripSchedule] {
        struct Origin: Hashable {
            let latitude: Double
            let longitude: Double
        }

        var origins: Set<Origin> = []
        var monitored: [TripSchedule] = []
        // Core Location allows 20 conditions. Reserve one for the ordinary armed plan.
        for schedule in schedules where schedule.status == .scheduled || schedule.status == .waitingForArrival {
            let endpoint = schedule.plan.start
            let origin = Origin(latitude: endpoint.latitude, longitude: endpoint.longitude)
            if origins.insert(origin).inserted { monitored.append(schedule) }
            if monitored.count == 19 { break }
        }
        return monitored
    }

    func watch(onRegionEvent: @MainActor () async -> Void) async {
        let monitor = await openMonitor()
        do {
            for try await event in await monitor.events {
                guard !Task.isCancelled else { return }
                if event.state == .satisfied || event.state == .unsatisfied {
                    await onRegionEvent()
                }
            }
        } catch {}
    }

    private func openMonitor() async -> CLMonitor {
        if let monitor { return monitor }
        let task = opening ?? Task { await CLMonitor("BlackBoxTripSchedules") }
        opening = task
        let opened = await task.value
        monitor = opened
        opening = nil
        return opened
    }

    private func identifier(_ schedule: TripSchedule) -> String {
        "schedule" + schedule.id.filter { $0.isLetter || $0.isNumber } + "r" + String(schedule.revision)
    }
}
