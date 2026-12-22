import Foundation

nonisolated struct TripIncidentSuggestion: Identifiable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable {
        case hardBraking
        case impact

        var title: String {
            switch self {
            case .hardBraking: "Possible hard braking"
            case .impact: "Possible impact"
            }
        }
    }

    enum Footage: Equatable, Sendable {
        case complete
        case partial
        case unavailable
    }

    let id: UUID
    let sessionID: String
    let timestamp: Date
    let kind: Kind
    let position: TripBookmark.Position?

    var bookmark: TripBookmark {
        TripBookmark(id: id, sessionID: sessionID, timestamp: timestamp, origin: .suggestion, position: position)
    }

    func footage(in ranges: [Range<Date>]) -> Footage {
        guard ranges.contains(where: { $0.contains(timestamp) }) else { return .unavailable }
        let excerpt = TripBookmark.excerptWindow(at: timestamp)
        var coveredUntil = excerpt.lowerBound
        for range in ranges.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            if range.lowerBound > coveredUntil { break }
            coveredUntil = max(coveredUntil, range.upperBound)
            if coveredUntil >= excerpt.upperBound { return .complete }
        }
        return .partial
    }
}
