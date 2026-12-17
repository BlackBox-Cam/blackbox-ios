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
    }

    let fixes: [Fix]
    let sections: [Section]
    let coverage: Coverage
    let region: MKCoordinateRegion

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
