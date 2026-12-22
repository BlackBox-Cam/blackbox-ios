import Foundation

nonisolated struct TripAttachment: Identifiable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable {
        case photo
        case video

        var title: String { self == .photo ? "Photo" : "Short video" }
        var fileExtension: String { self == .photo ? "jpg" : "mov" }
    }

    enum State: String, Codable, Sendable {
        case capturing
        case draft
        case saved
    }

    struct Placement: Codable, Equatable, Sendable {
        enum Origin: String, Codable, Sendable {
            case capture
            case manual
        }

        let latitude: Double
        let longitude: Double
        let fixTime: Date
        let origin: Origin
    }

    let id: UUID
    let sessionID: String
    let kind: Kind
    let capturedAt: Date?
    let state: State
    let placement: Placement?
}
