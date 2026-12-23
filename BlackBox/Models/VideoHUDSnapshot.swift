import Foundation

nonisolated struct VideoHUDSnapshot: Sendable {
    struct Fix: Sendable {
        let timestamp: Date
        let coordinates: String
        var place: String?
        var placeResolvedAt: Date?
    }

    var showsLocation = true
    var speed = "0 km/h"
    private(set) var fixes: [Fix] = []

    mutating func record(_ fix: Fix) {
        if fixes.last?.timestamp == fix.timestamp {
            fixes[fixes.count - 1] = fix
        } else {
            guard fixes.last.map({ $0.timestamp < fix.timestamp }) ?? true else { return }
            fixes.append(fix)
            if fixes.count > 12 { fixes.removeFirst() }
        }
    }

    mutating func clearLocation() { fixes.removeAll(keepingCapacity: true) }

    enum Location: Equatable {
        case known(place: String, coordinates: String)
        case unnamed(coordinates: String)
        case unavailable(lastFixSecondsAgo: Int?)
    }

    func location(at captureTime: Date?) -> Location? {
        guard showsLocation else { return nil }
        guard let captureTime, let fix = fixes.last(where: { captureTime.timeIntervalSince($0.timestamp) >= 0 }) else {
            return .unavailable(lastFixSecondsAgo: nil)
        }
        let age = captureTime.timeIntervalSince(fix.timestamp)
        guard age <= 10 else { return .unavailable(lastFixSecondsAgo: Int(age)) }
        if let place = fix.place, let resolvedAt = fix.placeResolvedAt, resolvedAt <= captureTime {
            return .known(place: place, coordinates: fix.coordinates)
        }
        return .unnamed(coordinates: fix.coordinates)
    }
}
