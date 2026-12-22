import Foundation
import UserNotifications

@MainActor
final class TripScheduleReminders {
    private let center = UNUserNotificationCenter.current()

    func replace(for schedule: TripSchedule, requestPermission: Bool = true) async {
        let id = identifier(for: schedule.id)
        center.removePendingNotificationRequests(withIdentifiers: [id])
        let settings = await center.notificationSettings()
        if settings.authorizationStatus == .denied { return }
        if settings.authorizationStatus == .notDetermined {
            guard requestPermission else { return }
            guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
        }
        let delay = schedule.scheduledAt.timeIntervalSinceNow - 600
        let content = UNMutableNotificationContent()
        content.title = "Scheduled trip"
        content.body = "Your trip is scheduled for \(schedule.displayTime) (\(schedule.timeZoneID))."
        content.sound = .default
        content.userInfo["scheduleRevision"] = schedule.revision
        let trigger = delay > 0 ? UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false) : nil
        try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    func reconcile(_ schedules: [TripSchedule]) async {
        let pending = await center.pendingNotificationRequests()
        let expected = Dictionary(uniqueKeysWithValues: schedules.filter { $0.status == .scheduled }.map {
            (identifier(for: $0.id), $0)
        })
        let existing = Dictionary(uniqueKeysWithValues: pending.filter {
            $0.identifier.hasPrefix("trip-schedule.")
        }.map { ($0.identifier, $0) })
        let obsolete = existing.filter { id, request in
            expected[id]?.revision != request.content.userInfo["scheduleRevision"] as? Int
                || expected[id] == nil
        }.map(\.key)
        center.removePendingNotificationRequests(withIdentifiers: obsolete)
        for (id, schedule) in expected where existing[id] == nil || obsolete.contains(id) {
            guard schedule.scheduledAt.timeIntervalSinceNow > 600 else { continue }
            await replace(for: schedule, requestPermission: false)
        }
    }

    private var isDelivering = false

    func deliverEvents(database: DatabaseManagerProtocol) async {
        guard !isDelivering else { return }
        isDelivering = true
        defer { isDelivering = false }
        guard let events = try? await database.pendingScheduleEvents(), !events.isEmpty else { return }
        let settings = await center.notificationSettings()
        let delivered = await center.deliveredNotifications()
        let pending = await center.pendingNotificationRequests()
        let existing = Set(delivered.map(\.request.identifier) + pending.map(\.identifier))
        for event in events {
            do {
                if settings.authorizationStatus != .denied,
                   settings.authorizationStatus != .notDetermined,
                   !existing.contains(event.notificationID) {
                    let ended = event.kind == .end
                    let content = UNMutableNotificationContent()
                    content.title = ended ? "Trip ended" : "Trip started"
                    content.body = ended ? "BlackBox finished recording your trip." : "BlackBox is recording your trip."
                    content.sound = .default
                    try await center.add(UNNotificationRequest(
                        identifier: event.notificationID, content: content, trigger: nil
                    ))
                }
                try await database.acknowledgeScheduleEvent(event)
            } catch {
                return
            }
        }
    }

    func cancel(scheduleID: String) {
        center.removePendingNotificationRequests(withIdentifiers: [identifier(for: scheduleID)])
    }

    private func identifier(for scheduleID: String) -> String { "trip-schedule." + scheduleID }
}
