import Foundation
import MapKit

nonisolated struct RecordedRoute: Sendable {
    enum Coverage: Sendable {
        case recorded
        case partial
        case checkpoints
    }

    struct Fix: Identifiable, Sendable {
        let id: Int
        let timestamp: Date
        let latitude: Double
        let longitude: Double
        let speedKmh: Double?

        var coordinate: CLLocationCoordinate2D {
            CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        }
    }

    struct Section: Identifiable, Sendable {
        let id: Int
        let coordinates: [CLLocationCoordinate2D]
        var lastFixID: Int? = nil
    }

    let fixes: [Fix]
    let sections: [Section]
    let coverage: Coverage
    let region: MKCoordinateRegion

    /// Locate the playhead only inside original, contiguous recorded evidence.
    func playbackCoordinate(at timestamp: Date) -> CLLocationCoordinate2D? {
        var lower = 0
        var upper = fixes.count
        while lower < upper {
            let middle = (lower + upper) / 2
            if fixes[middle].timestamp < timestamp { lower = middle + 1 }
            else { upper = middle }
        }
        if lower < fixes.count, fixes[lower].timestamp == timestamp { return fixes[lower].coordinate }
        guard coverage != .checkpoints, lower > 0, lower < fixes.count else { return nil }
        let first = fixes[lower - 1]
        let next = fixes[lower]
        guard sections.contains(where: { $0.id <= first.id && ($0.lastFixID ?? $0.id) >= next.id }) else { return nil }
        let interval = next.timestamp.timeIntervalSince(first.timestamp)
        guard interval > 0 else { return nil }
        let fraction = timestamp.timeIntervalSince(first.timestamp) / interval
        var delta = next.longitude - first.longitude
        if delta > 180 { delta -= 360 }
        if delta < -180 { delta += 360 }
        let longitude = first.longitude + delta * fraction
        let wrapped = longitude > 180 ? longitude - 360 : (longitude < -180 ? longitude + 360 : longitude)
        return .init(latitude: first.latitude + (next.latitude - first.latitude) * fraction, longitude: wrapped)
    }

    /// A map tap may resolve to an original fix or a point inside a recorded section.
    /// The fix recorded closest to `time`.
    func fix(closestTo time: Date) -> Fix? {
        guard !fixes.isEmpty else { return nil }
        var low = 0, high = fixes.count - 1
        while low < high {
            let mid = (low + high) / 2
            if fixes[mid].timestamp < time { low = mid + 1 } else { high = mid }
        }
        guard low > 0 else { return fixes[low] }
        let before = fixes[low - 1], after = fixes[low]
        return time.timeIntervalSince(before.timestamp) <= after.timestamp.timeIntervalSince(time) ? before : after
    }

    /// The time on the recorded route nearest `coordinate`, no further than `within` metres away.
    func playbackAnchor(near coordinate: CLLocationCoordinate2D, preferredTime: Date?, within: Double = 75) -> Date? {
        guard CLLocationCoordinate2DIsValid(coordinate) else { return nil }
        let target = MKMapPoint(coordinate)
        let world = MKMapRect.world.width
        let metresPerPoint = MKMetersPerMapPointAtLatitude(coordinate.latitude)
        guard metresPerPoint > 0 else { return nil }
        var best: (time: Date, metres: Double)?

        func localPoint(_ fix: Fix) -> CGPoint {
            let point = MKMapPoint(fix.coordinate)
            var x = point.x - target.x
            if x > world / 2 { x -= world }
            if x < -world / 2 { x += world }
            return CGPoint(x: x, y: point.y - target.y)
        }

        func consider(_ time: Date, x: Double, y: Double) {
            let metres = hypot(x, y) * metresPerPoint
            guard metres <= within else { return }
            if let best {
                if metres > best.metres + 0.5 { return }
                if abs(metres - best.metres) <= 0.5 {
                    guard let preferredTime,
                          abs(time.timeIntervalSince(preferredTime)) < abs(best.time.timeIntervalSince(preferredTime))
                    else { return }
                }
            }
            best = (time, metres)
        }

        for fix in fixes {
            let p = localPoint(fix)
            consider(fix.timestamp, x: p.x, y: p.y)
        }
        if coverage != .checkpoints {
            for section in sections {
                guard let last = section.lastFixID, section.id >= 0, last < fixes.count, section.id < last else { continue }
                for index in section.id..<last {
                    let first = fixes[index]
                    let next = fixes[index + 1]
                    let p = localPoint(first)
                    let q = localPoint(next)
                    let dx = q.x - p.x
                    let dy = q.y - p.y
                    let length = dx * dx + dy * dy
                    guard length > 0, abs(dx) < world / 2 else { continue }
                    let fraction = min(max(-(p.x * dx + p.y * dy) / length, 0), 1)
                    let time = first.timestamp.addingTimeInterval(next.timestamp.timeIntervalSince(first.timestamp) * fraction)
                    consider(time, x: p.x + dx * fraction, y: p.y + dy * fraction)
                }
            }
        }
        return best?.time
    }

    func nearestFix(to coordinate: CLLocationCoordinate2D) -> Fix? {
        guard CLLocationCoordinate2DIsValid(coordinate) else { return nil }
        let target = MKMapPoint(coordinate)
        var closest: Fix?
        var bestDistance = Double.infinity
        for fix in fixes {
            let point = MKMapPoint(fix.coordinate)
            let deltaX = abs(point.x - target.x)
            let x = min(deltaX, MKMapRect.world.width - deltaX)
            let y = point.y - target.y
            let squaredDistance = x * x + y * y
            if squaredDistance < bestDistance {
                bestDistance = squaredDistance
                closest = fix
            }
        }
        return closest
    }
}
