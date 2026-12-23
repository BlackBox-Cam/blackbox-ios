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
            case .tripUnavailable: "This GPS-only trip is no longer available."
            case .noRoute: "This trip has no recorded GPS fixes to export."
            case .imageUnavailable: "Couldn’t render the trip summary image."
            }
        }
    }

    let database: DatabaseManagerProtocol

    func file(for request: TripExportRequest) async throws -> URL {
        guard let session = try await database.fetchSession(id: request.sessionID),
              session.recordingMode == .noMedia, session.endTime != nil else {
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
            let durations = try await stopDurations(plan: plan, visits: visits, end: session.endTime)
            let view = TripSummaryExportImage(session: session, route: route, metrics: request.metrics, stopDurations: durations)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            guard let png = renderer.uiImage?.pngData() else { throw ExportError.imageUnavailable }
            data = png
        }
        try Task.checkCancellation()
        let url = try await Self.write(data, format: request.format)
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

    private func stopDurations(plan: PlannedTrip?, visits: [TripStopVisit], end: Date?) -> [String] {
        (plan?.stops ?? []).enumerated().compactMap { index, stop in
            guard let visit = visits.first(where: { $0.id == stop.id }) else { return nil }
            if visit.isSkipped { return "Stop \(index + 1) · skipped" }
            guard let finish = visit.dwellEnd ?? end else { return nil }
            let duration = Duration.seconds(max(0, finish.timeIntervalSince(visit.arrivalTime)))
                .formatted(.time(pattern: .hourMinuteSecond))
            return "Stop \(index + 1) · \(duration)"
        }
    }

    @concurrent
    private static func write(_ data: Data, format: TripExportRequest.Format) async throws -> URL {
        let directory = TemporaryShareFiles.directory()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(path: "\(format.fileStem)-\(UUID().uuidString).\(format.rawValue)")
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
