import Foundation
import SwiftUI

@MainActor
struct TripExportService {
    enum ExportError: LocalizedError {
        case tripUnavailable
        case noRoute
        case imageUnavailable

        var errorDescription: String? {
            switch self {
            case .tripUnavailable: "This trip is no longer available."
            case .noRoute: "This trip has no recorded GPS fixes to export."
            case .imageUnavailable: "Couldn’t render the trip summary image."
            }
        }
    }

    let database: DatabaseManagerProtocol

    func file(for request: TripExportRequest) async throws -> URL {
        guard let session = try await database.fetchSession(id: request.sessionID), session.endTime != nil else {
            throw ExportError.tripUnavailable
        }
        let route = try await RecordedRouteLoader(database: database).load(session)
        let data: Data
        switch request.format {
        case .gpx:
            data = try await gpxData(route)
        case .summaryImage:
            async let plan = database.fetchPlan(sessionID: session.id)
            async let visits = database.fetchStopVisits(sessionID: session.id)
            async let added = database.fetchAddedStops(sessionID: session.id)
            let loadedPlan = try await plan
            let loadedVisits = try await visits
            let allStops = TripAddedStop.itinerary(planned: loadedPlan?.stops ?? [], added: (try? await added) ?? [])
            let stops: TripSummaryExportImage.Stops? = allStops.isEmpty ? nil : .init(
                visited: allStops.filter { stop in
                    loadedVisits.contains { $0.id == stop.id && !$0.isSkipped }
                }.count,
                total: allStops.count
            )
            var mapImage: UIImage?
            if let route {
                let pins = TripStopPin.pins(stops: allStops) { stop in loadedVisits.first { $0.id == stop.id } }
                mapImage = await TripSummaryMap.image(for: route, stops: pins)
            }
            let view = TripSummaryExportImage(
                session: session, route: route, metrics: request.metrics,
                places: loadedPlan.map { (start: $0.start.name, end: $0.end.name) }, stops: stops,
                mapImage: mapImage
            )
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            guard let png = renderer.uiImage?.pngData() else { throw ExportError.imageUnavailable }
            data = png
        }
        try Task.checkCancellation()
        let url = try await Self.write(data, format: request.format, name: request.fileName)
        do {
            guard try await database.fetchSession(id: request.sessionID) != nil else { throw ExportError.tripUnavailable }
            try Task.checkCancellation()
            return url
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }

    @concurrent
    private func gpxData(_ route: RecordedRoute?) async throws -> Data {
        guard let route, let data = try TripGPXEncoder.encode(route) else { throw ExportError.noRoute }
        return data
    }

    @concurrent
    private static func write(_ data: Data, format: TripExportRequest.Format, name: String?) async throws -> URL {
        let directory = TemporaryShareFiles.directory()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let stem = name.map { $0.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "") }
            .flatMap { $0.isEmpty ? nil : $0 } ?? "\(format.fileStem)-\(UUID().uuidString)"
        var url = directory.appending(path: "\(stem).\(format.rawValue)")
        if FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) {
            url = directory.appending(path: "\(stem) \(UUID().uuidString.prefix(4)).\(format.rawValue)")
        }
        do {
            try Task.checkCancellation()
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            try Task.checkCancellation()
            return url
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }
}
