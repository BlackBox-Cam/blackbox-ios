import Foundation

nonisolated struct VideoHUDSnapshot: Sendable {
    struct Fix: Sendable {
        let timestamp: Date
        let coordinates: String
        var place: String?
        var placeResolvedAt: Date?
    }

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

    func locationLines(at captureTime: Date?) -> (place: String, coordinates: String) {
        guard let captureTime,
              let fix = fixes.last(where: { $0.timestamp <= captureTime }),
              captureTime.timeIntervalSince(fix.timestamp) <= 10 else {
            return ("Place unavailable", "GPS unavailable")
        }
        let place = fix.placeResolvedAt.map { $0 <= captureTime } == true ? fix.place : nil
        return (place ?? "Place unavailable", fix.coordinates)
    }
}
