import Foundation

nonisolated struct TripScheduleEvent: Sendable {
    enum Kind: String, Sendable { case start, end }

    let sessionID: String
    let kind: Kind

    var notificationID: String { "trip-automatic." + sessionID + "." + kind.rawValue }
}
