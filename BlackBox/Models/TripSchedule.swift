import Foundation

nonisolated struct TripSchedule: Equatable, Identifiable, Sendable {
    enum Status: String, Sendable {
        case scheduled
        case waitingForArrival
        case conflict
        case starting
        case started

        var title: String {
            switch self {
            case .scheduled: "Scheduled"
            case .waitingForArrival: "Missed start · Waiting for arrival"
            case .conflict: "Missed start · Another trip was active"
            case .starting: "Starting"
            case .started: "Started"
            }
        }

        var isEditable: Bool { self != .starting && self != .started }
    }

    let id: String
    let revision: Int
    let confirmationOrder: Int64
    let confirmedAt: Date
    let scheduledAt: Date
    let timeZoneID: String
    let plan: PlannedTrip
    let status: Status
    let actualStart: Date?
    let observedOutside: Bool

    var displayTimeZone: TimeZone { TimeZone(identifier: timeZoneID) ?? .gmt }

    var displayTime: String {
        scheduledAt.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, timeZone: displayTimeZone))
    }
}
