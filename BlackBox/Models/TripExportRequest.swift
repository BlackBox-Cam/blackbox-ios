import Foundation

nonisolated struct TripExportRequest: Hashable, Sendable {
    enum Format: String, CaseIterable, Identifiable, Sendable {
        case summaryImage = "png"
        case gpx

        var id: Self { self }
        var title: String {
            switch self {
            case .summaryImage: "Trip summary image"
            case .gpx: "GPX route"
            }
        }

        var disclosure: String {
            switch self {
            case .summaryImage: "This image reveals your recorded route and the places it passes through."
            case .gpx: "This GPX file includes precise recorded locations and timestamps."
            }
        }

        var fileStem: String {
            switch self {
            case .summaryImage: "Trip-Summary"
            case .gpx: "Trip-Route"
            }
        }
    }

    struct Metrics: Hashable, Sendable {
        let duration: String
        let distance: String
        let averageSpeed: String
        let topSpeed: String

        init(duration: String, distance: String, averageSpeed: String, topSpeed: String, hasSpeed: Bool) {
            self.duration = duration
            self.distance = distance
            self.averageSpeed = hasSpeed ? averageSpeed : "Unavailable"
            self.topSpeed = hasSpeed ? topSpeed : "Unavailable"
        }
    }

    let sessionID: String
    let format: Format
    let metrics: Metrics
    /// The shared file's name without its extension, such as "Trip 22 Dec 0742". `nil` uses a
    /// generic name.
    var fileName: String? = nil
}
