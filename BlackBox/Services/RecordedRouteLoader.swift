import Foundation
import MapKit

nonisolated struct RecordedRouteLoader: Sendable {
    let database: DatabaseManagerProtocol

    @concurrent
    func load(_ session: Session) async throws -> RecordedRoute? {
        let batches = try await database.fetchTraceBatches(sessionID: session.id)
        try Task.checkCancellation()

        if !batches.isEmpty {
            var sections: [[RecordedRoute.Fix]] = []
            var current: [RecordedRoute.Fix] = []
            var index = 0
            var partial = session.traceIncomplete == true || session.distanceCoverage == .partial

            for batch in batches {
                try Task.checkCancellation()
                for fix in batch.fixes {
                    if fix.precedingBoundary != nil, !current.isEmpty {
                        sections.append(current)
                        current = []
                    }
                    if fix.precedingBoundary == .gpsGap { partial = true }
                    current.append(RecordedRoute.Fix(
                        id: index, timestamp: fix.timestamp, latitude: fix.latitude, longitude: fix.longitude,
                        speedKmh: fix.speedMetresPerSecond.map { $0 * 3.6 }
                    ))
                    index += 1
                }
            }
            if !current.isEmpty { sections.append(current) }
            return try makeRoute(sections, coverage: partial ? .partial : .recorded)
        }

        // Phase 1 checkpoints supply a lower-detail route. A modern trip without a trace
        // should keep its unavailable state instead of silently falling back to sparse points.
        guard session.distanceCoverage == nil, session.traceIncomplete == nil else { return nil }
        let checkpoints = try await database.fetchLocationPoints(sessionId: session.id)
        var sections: [[RecordedRoute.Fix]] = []
        var current: [RecordedRoute.Fix] = []
        var index = 0

        for point in checkpoints {
            try Task.checkCancellation()
            let coordinate = CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude)
            let trusted = !point.isEstimated && (0...50).contains(point.accuracyMetres)
                && CLLocationCoordinate2DIsValid(coordinate)
            if !trusted || current.last.map({ point.timestamp.timeIntervalSince($0.timestamp) > 180 }) == true {
                if !current.isEmpty { sections.append(current) }
                current = []
            }
            guard trusted else { continue }
            current.append(RecordedRoute.Fix(
                id: index, timestamp: point.timestamp, latitude: point.latitude, longitude: point.longitude,
                speedKmh: point.speedKmh
            ))
            index += 1
        }
        if !current.isEmpty { sections.append(current) }
        return try makeRoute(sections, coverage: .checkpoints)
    }

    private func makeRoute(
        _ sections: [[RecordedRoute.Fix]],
        coverage: RecordedRoute.Coverage
    ) throws -> RecordedRoute? {
        let fixes = sections.flatMap { $0 }
        guard let first = fixes.first else { return nil }
        var minimumLatitude = first.latitude
        var maximumLatitude = first.latitude
        var minimumLongitudeOffset = 0.0
        var maximumLongitudeOffset = 0.0

        for fix in fixes {
            minimumLatitude = min(minimumLatitude, fix.latitude)
            maximumLatitude = max(maximumLatitude, fix.latitude)
            let offset = relativeLongitude(fix.longitude, to: first.longitude)
            minimumLongitudeOffset = min(minimumLongitudeOffset, offset)
            maximumLongitudeOffset = max(maximumLongitudeOffset, offset)
        }

        let latitude = (minimumLatitude + maximumLatitude) / 2
        let longitude = relativeLongitude(first.longitude + (minimumLongitudeOffset + maximumLongitudeOffset) / 2, to: 0)
        let region = MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: latitude, longitude: longitude),
            span: MKCoordinateSpan(
                latitudeDelta: min(180, max(0.003, (maximumLatitude - minimumLatitude) * 1.25)),
                longitudeDelta: min(360, max(0.003, (maximumLongitudeOffset - minimumLongitudeOffset) * 1.25))
            )
        )

        let renderingSections = try sections.compactMap { section -> RecordedRoute.Section? in
            guard let first = section.first else { return nil }
            return try RecordedRoute.Section(id: first.id, coordinates: simplify(section), lastFixID: section.last?.id)
        }
        return RecordedRoute(fixes: fixes, sections: renderingSections, coverage: coverage, region: region)
    }

    private func relativeLongitude(_ longitude: Double, to origin: Double) -> Double {
        let offset = longitude - origin
        if offset > 180 { return offset - 360 }
        if offset < -180 { return offset + 360 }
        return offset
    }

    /// Iterative Douglas–Peucker simplification for rendering only. Every original fix stays inspectable.
    private func simplify(_ fixes: [RecordedRoute.Fix]) throws -> [CLLocationCoordinate2D] {
        guard let first = fixes.first, fixes.count > 2 else { return fixes.map(\.coordinate) }
        let worldWidth = MKMapRect.world.width
        let originX = MKMapPoint(first.coordinate).x
        let points = fixes.map { fix in
            let mapped = MKMapPoint(fix.coordinate)
            let offset = mapped.x - originX
            let x = offset > worldWidth / 2 ? mapped.x - worldWidth
                : offset < -worldWidth / 2 ? mapped.x + worldWidth : mapped.x
            return MKMapPoint(x: x, y: mapped.y)
        }
        let tolerance = 8 / MKMetersPerMapPointAtLatitude(first.latitude)
        var kept: Set<Int> = [0, fixes.count - 1]
        var ranges = [(start: 0, end: fixes.count - 1)]

        while let range = ranges.popLast() {
            try Task.checkCancellation()
            var furthest: Int?
            var maximum = tolerance * tolerance
            for index in (range.start + 1)..<range.end {
                let error = squaredDistance(points[index], from: points[range.start], to: points[range.end])
                if error > maximum {
                    maximum = error
                    furthest = index
                }
            }
            if let furthest {
                kept.insert(furthest)
                ranges.append((range.start, furthest))
                ranges.append((furthest, range.end))
            }
        }

        return kept.sorted().map { fixes[$0].coordinate }
    }

    private func squaredDistance(_ point: MKMapPoint, from start: MKMapPoint, to end: MKMapPoint) -> Double {
        let x = end.x - start.x
        let y = end.y - start.y
        let length = x * x + y * y
        let projection = length == 0 ? 0 : min(1, max(0, ((point.x - start.x) * x + (point.y - start.y) * y) / length))
        let deltaX = point.x - start.x - projection * x
        let deltaY = point.y - start.y - projection * y
        return deltaX * deltaX + deltaY * deltaY
    }
}
